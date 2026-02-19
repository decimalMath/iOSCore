import Foundation
import Combine

public class CoordinatorStateApp {
    private var connectedStateApps: [AnyObject] = [] // Keep a reference to state apps to avoid deallocation

    public func addStateApp<B: AnyStateApp>(_ stateApp: StateApp<B>) {
        connectedStateApps.append(stateApp)
    }

    public func connect<AppA: AnyStateApp, AppB: AnyStateApp>(
        sourceApp: StateApp<AppA>,
        targetApp: StateApp<AppB>,
        transform: @escaping (AppA.Input?) -> AppB.Input?
    ) {
        sourceApp.lastProcessedInputPublisher()
            .compactMap { input in
                transform(input)
            }
            .sink { event in
                targetApp.dispatch(event, "CoordinatorStateApp")
            }
            .store(in: &sourceApp.subscriptions)

        // Track the target state app to avoid deallocation
        addStateApp(targetApp)
    }
}

public class StateApp<A: AnyStateApp>: ObservableObject {

    @Published private(set) var state: A.State
    private let lastProcessedInputSubject = PassthroughSubject<A.Input, Never>()

    internal var subscriptions = Set<AnyCancellable>()

    private weak var delegate: StateApp?
    private let queue: DispatchQueue
    public let eventContext: A.EventContext
    public let effectContext: A.EffectContext

    private(set) var inputChannel: Channel<A.StreamIn>?
    private var outputChannel: Channel<A.StreamOut>?

    private lazy var eventOperationQueue: OperationQueue = {
      var queue = OperationQueue()
      queue.name = "Input Events Operation Queue"
      queue.maxConcurrentOperationCount = 1
      return queue
    }()
    
    private lazy var effectsOperationQueue: OperationQueue = {
      var queue = OperationQueue()
      queue.name = "Effects Operation Queue"
      queue.maxConcurrentOperationCount = 5
      return queue
    }()

    public init(
        _ state: A.State = A.initialState(),
        eventContext: A.EventContext,
        effectContext: A.EffectContext,
        queue: DispatchQueue = DispatchQueue.main
    ) {
        self.state = state
        self.queue = queue
        self.eventContext = eventContext
        self.effectContext = effectContext

        if A.StreamIn.self != Never.self {
            inputChannel = Channel<A.StreamIn>()
        }
        if A.StreamOut.self != Never.self {
            outputChannel = Channel<A.StreamOut>()
        }
    }

    @discardableResult
    public func dispatch(_ event: A.Input, _ logger: String = #function) -> Operation {
        let operation = EventOperation(logger, event, delegate: self)
        eventOperationQueue.addOperation(operation)
        return operation
    }
    
    private func process(event: A.Input) -> Next<A.State, A.Effect> {
        queue.sync {
            let next = A.handle(event: event, with: state, and: eventContext)
            if let newState = next.state, newState != self.state {
                self.state = newState
                setupStreamingIfNeeded()
            }
            self.lastProcessedInputSubject.send(event)
            return Next(state: next.state ?? self.state, effects: next.effects)
        }
    }
    
    private func process(_ logger: String, effect: A.Effect, context: A.State) {
        let app = AnyDispatch(
            closure: { [weak self] (event: A.Input) in
                guard let self = self else { return Operation() }
                return self.dispatch(event, "process of (\(logger))")
            },
            context: self.effectContext
        )
        A.handle(effect: effect, with: context, on: app)
    }

    public func lastProcessedInputPublisher() -> AnyPublisher<A.Input, Never> {
        lastProcessedInputSubject.eraseToAnyPublisher()
    }

    private func setupStreamingIfNeeded() {
        guard let inputChannel = inputChannel, let outputChannel = outputChannel else { return }

        if A.needsStreaming(state) {
            A.setupStreaming(
                inputChannel: inputChannel,
                outputChannel: outputChannel,
                with: state,
                and: effectContext
            )
        }
    }

    // Expose the output channel for external observation (if needed)
    public func outputChannelPublisher() -> AsyncStream<A.StreamOut>? {
        guard let outputChannel = outputChannel else { return nil }
        return outputChannel.receive()
    }
}

extension StateApp where A.EventContext == Void {
    public convenience init(
        _ state: A.State = A.initialState(),
        effectContext: A.EffectContext,
        queue: DispatchQueue = DispatchQueue.main
    ) {
        self.init(state, eventContext: (), effectContext: effectContext, queue: queue)
    }
}

/*
 Extension for Operation. They handle threading.
 */
extension StateApp {
    class EventOperation: Operation, @unchecked Sendable {
        public let event: A.Input
        private weak var delegate: StateApp<A>?
        private let logger: String

        init(_ logger: String, _ event: A.Input, delegate: StateApp<A>) {
            self.logger = logger
            self.event = event
            self.delegate = delegate
        }


        
        override func main() {
            guard let delegate = delegate, isCancelled == false else {
                print(" ❌ \(event) was cancelled")
                return
            }

            print(" ✅ (\(logger)) -- Stack for -> \(String(describing: event).prefix(100))")
            let next = delegate.process(event: event)

            guard isCancelled == false else {
                print(" ❌ \(event) was cancelled")
                return
            }
            
            guard let nextState = next.state else {
                fatalError("At this point, it shouldn't be nil")
            }
            
            next.effects.map {
                EffectOperation(logger, $0, context: nextState, delegate: delegate, eventOperation: self)
            }.forEach {
                delegate.effectsOperationQueue.addOperation($0)
            }
        }
    }

    class EffectOperation: Operation, @unchecked Sendable {
        private let effect: A.Effect
        private let context: A.State
        private weak var delegate: StateApp<A>?
        private var eventOperation: EventOperation
        private let logger: String

        init(_ logger: String, _ effect: A.Effect, context: A.State, delegate: StateApp<A>, eventOperation: EventOperation) {
            self.logger = logger
            self.effect = effect
            self.context = context
            self.delegate = delegate
            self.eventOperation = eventOperation
        }
        
        override func main() {
            // INFO: No one retains this operation, so this
            //       would never happen
            guard isCancelled == false else {
                print(" ❌ Cancel because of effect was cancelled")
                return
            }

            // The effect shouldn't take place if the event that triggered it
            // was cancelled
            guard eventOperation.isCancelled == false else {
                print("Cancelled because \(eventOperation.event) was cancelled")
                return
            }

            delegate?.process(logger, effect: effect, context: context)
        }
    }
}

/// A thread-safe channel for streaming and broadcasting messages
public class Channel<T> {
    private let newMessage = PassthroughSubject<T, Never>()
    
    func send(_ value: T) {
        newMessage.send(value)
    }
    
    func receive() -> AsyncStream<T> {
        AsyncStream { continuation in
            let subscription = newMessage.sink { value in
                continuation.yield(value)
            }
            
            continuation.onTermination = { _ in
                subscription.cancel()
            }
        }
    }
    
    func publisher() -> AnyPublisher<T, Never> {
        newMessage.eraseToAnyPublisher()
    }
}


extension StateApp {
    var streamInType: Any.Type {
        return A.StreamIn.self
    }

    var streamOutType: Any.Type {
        return A.StreamOut.self
    }

    func connectTo<B: AnyStateApp>(_ target: StateApp<B>) async throws where A.StreamOut == B.StreamIn {
        // Link outputChannel to target's inputChannel
        if let outputChannel = self.outputChannelPublisher(),
           let inputChannel = target.inputChannel {
            Task {
                for await output in outputChannel {
                    inputChannel.send(output)
                }
            }
        }

        // Optionally observe the final outputs from the target
        if let outputChannel = target.outputChannelPublisher() {
            Task {
                for await output in outputChannel {
                    print("\(type(of: self)) Output: \(output)")
                }
            }
        }
    }
}
