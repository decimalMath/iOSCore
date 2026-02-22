import Foundation

public struct AnyDispatch<T: Sendable, C: Sendable>: Sendable {
    private let closure: @Sendable (T) -> Operation
    public let context: C
    
    init(closure: @escaping @Sendable (T) -> Operation, context: C) {
        self.closure = closure
        self.context = context
    }

    @discardableResult
    public func dispatch(event: T) -> Operation {
        closure(event)
    }
}

public struct Next<State: Sendable, Effect: Sendable>: Sendable {
    public let state: State?
    public let effects: [Effect]

    public init(state: State?, effects: [Effect]) {
        self.state = state
        self.effects = effects
    }

    public static func update(state: State) -> Next<State, Effect> {
        return Next(state: state, effects: [])
    }

    public static func with(_ effects: Effect...) -> Next<State, Effect> {
        return Next(state: nil, effects: effects)
    }

    public static var none: Next<State, Effect> {
        return Next(state: nil, effects: [])
    }
}

public protocol AnyStateApp {
    associatedtype EventContext: Sendable = Void
    associatedtype EffectContext: Sendable
    associatedtype Input: Sendable
    associatedtype State: Equatable & Sendable
    associatedtype Effect: Sendable

    static func initialState() -> State

    /// Pure: returns new state + effect descriptors. No side effects allowed.
    static func handle(
        event: Input,
        with state: State,
        and context: EventContext
    ) -> Next<State, Effect>

    /// Impure: executes side effects and can dispatch new events.
    static func handle(
        effect: Effect,
        with state: State,
        on app: AnyDispatch<Self.Input, Self.EffectContext>
    )
}
