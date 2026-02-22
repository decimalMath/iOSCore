import Foundation
import Observation

@Observable
public final class StateApp<A: AnyStateApp> {

    public private(set) var state: A.State

    @ObservationIgnored
    private var eventContinuations: [UUID: AsyncStream<A.Input>.Continuation] = [:]
    @ObservationIgnored
    private var forwardTasks: [Task<Void, Never>] = []

    @ObservationIgnored
    private let queue: DispatchQueue
    @ObservationIgnored
    package let eventContext: A.EventContext
    @ObservationIgnored
    package let effectContext: A.EffectContext
    
    static var tag: String {
        String(describing: A.self)
            .replacingOccurrences(of: "RepositoryApp<", with: "")
            .replacingOccurrences(of: ">", with: "")
    }

    @ObservationIgnored
    private lazy var eventOperationQueue: OperationQueue = {
      var queue = OperationQueue()
      queue.name = "Input Events Operation Queue"
      queue.maxConcurrentOperationCount = 1
      return queue
    }()
    
    @ObservationIgnored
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
            let oldState = state
            let next = A.handle(event: event, with: state, and: eventContext)
            if let newState = next.state, newState != self.state {
                self.state = newState
            }
            
            let stateChanged = next.state != nil && next.state != oldState
            let delta = stateChanged ? Self.stateDiff(old: oldState, new: self.state) : nil
            if let delta = delta, !delta.isEmpty {
                print("  [\(Self.tag)] state: \(delta)")
            }
            
            for continuation in self.eventContinuations.values {
                continuation.yield(event)
            }
            return Next(state: next.state ?? self.state, effects: next.effects)
        }
    }
    
    private func process(_ logger: String, effect: A.Effect, context: A.State) {
        let app = AnyDispatch(
            closure: { [weak self] (event: A.Input) in
                guard let self = self else { return Operation() }
                return self.dispatch(event, logger)
            },
            context: self.effectContext
        )
        A.handle(effect: effect, with: context, on: app)
    }

    /// Returns a new AsyncStream that receives all processed events.
    /// Each caller gets its own independent stream (broadcast).
    public func events() -> AsyncStream<A.Input> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<A.Input>.makeStream()
        eventContinuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            self?.eventContinuations.removeValue(forKey: id)
        }
        return stream
    }
    
    private static func stateDiff(old: A.State, new: A.State) -> String {
        let oldMirror = Mirror(reflecting: old)
        let newMirror = Mirror(reflecting: new)
        
        var diffs: [String] = []
        let oldChildren = Array(oldMirror.children)
        let newChildren = Array(newMirror.children)
        
        for (oldChild, newChild) in zip(oldChildren, newChildren) {
            let oldDesc = String(describing: oldChild.value)
            let newDesc = String(describing: newChild.value)
            if oldDesc != newDesc {
                let label = oldChild.label ?? "?"
                diffs.append("\(label): \(oldDesc.prefix(30)) → \(newDesc.prefix(30))")
            }
        }
        return diffs.joined(separator: ", ")
    }

    deinit {
        eventOperationQueue.cancelAllOperations()
        effectsOperationQueue.cancelAllOperations()
        for continuation in eventContinuations.values {
            continuation.finish()
        }
        forwardTasks.forEach { $0.cancel() }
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
    public func forward<B: AnyStateApp>(
        to target: StateApp<B>,
        transform: @escaping @Sendable (A.Input) -> B.Input?
    ) {
        let task = Task { [weak self, weak target] in
            guard let events = self?.events() else { return }
            for await event in events {
                guard let target else { break }
                if let mapped = transform(event) {
                    target.dispatch(mapped, "forward")
                }
            }
        }
        forwardTasks.append(task)
    }
}

// MARK: - Operations

extension StateApp {
    class EventOperation: Operation, @unchecked Sendable {
        let event: A.Input
        private weak var delegate: StateApp<A>?
        private let logger: String

        init(_ logger: String, _ event: A.Input, delegate: StateApp<A>) {
            self.logger = logger
            self.event = event
            self.delegate = delegate
        }

        override func main() {
            let eventName = String(describing: event).prefix(100)
            
            guard let delegate = delegate, isCancelled == false else {
                print("❌ [\(StateApp.tag)] \(eventName) — cancelled")
                return
            }

            print("← [\(StateApp.tag)] \(eventName)  ⸨\(logger)⸩")
            let next = delegate.process(event: event)

            guard isCancelled == false else {
                print("❌ [\(StateApp.tag)] \(eventName) — cancelled after processing")
                return
            }
            
            guard let nextState = next.state else {
                fatalError("At this point, it shouldn't be nil")
            }
            
            if !next.effects.isEmpty {
                let names = next.effects.map { String(describing: $0).prefix(60) }
                print("→ [\(StateApp.tag)] effects: \(names.joined(separator: ", "))")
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
            let effectName = String(describing: effect).prefix(80)
            
            guard isCancelled == false else {
                print("❌ [\(StateApp.tag)] effect \(effectName) — cancelled")
                return
            }

            guard eventOperation.isCancelled == false else {
                let eventName = String(describing: eventOperation.event).prefix(60)
                print("❌ [\(StateApp.tag)] effect \(effectName) — parent event \(eventName) cancelled")
                return
            }

            print("  ⚡[\(StateApp.tag)] \(effectName)")
            delegate?.process(logger, effect: effect, context: context)
        }
    }
}
