import Foundation
import Combine

public class StateApp<A: AnyStateApp>: ObservableObject {

    @Published private(set) var state: A.State
    private let lastProcessedInputSubject = PassthroughSubject<A.Input, Never>()

    internal var subscriptions = Set<AnyCancellable>()

    private weak var delegate: StateApp?
    private let queue: DispatchQueue
    public let eventContext: A.EventContext
    public let effectContext: A.EffectContext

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

// MARK: - Composition

extension StateApp {
    /// Forwards processed inputs from this app to a target app via a pure transform.
    /// The transform maps this app's Input to the target's Input (or nil to skip).
    /// Subscriptions are stored on the source app -- no coordinator object needed.
    public func forward<B: AnyStateApp>(
        to target: StateApp<B>,
        transform: @escaping (A.Input) -> B.Input?
    ) {
        self.lastProcessedInputPublisher()
            .compactMap { transform($0) }
            .sink { target.dispatch($0, "forward") }
            .store(in: &self.subscriptions)
    }
}

// MARK: - Operations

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
            guard isCancelled == false else {
                print(" ❌ Cancel because of effect was cancelled")
                return
            }

            guard eventOperation.isCancelled == false else {
                print("Cancelled because \(eventOperation.event) was cancelled")
                return
            }

            delegate?.process(logger, effect: effect, context: context)
        }
    }
}
