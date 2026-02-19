//
//  AnyStateApp.swift
//  Core
//
//  Created by 1Hyper Space on 4/9/21.
//

import Foundation

public struct AnyDispatch<T, C> {
    private let closure: (T) -> Operation
    let context: C
    init(closure: @escaping (T) -> Operation, context: C) {
        self.closure = closure
        self.context = context
    }

    @discardableResult
    func dispatch(event: T) -> Operation {
        closure(event)
    }
}

public struct Next<State, Effect> {
    let state: State?
    let effects: [Effect]

    public init(state: State?, effects: [Effect]) {
        self.state = state
        self.effects = effects
    }

    static func update(state: State) -> Next<State, Effect> {
        return Next(state: state, effects: [])
    }

    static func with(_ effects: Effect...) -> Next<State, Effect> {
        return Next(state: nil, effects: effects)
    }

    static var none: Next<State, Effect> {
        return Next(state: nil, effects: [])
    }
}

public protocol AnyStateApp {
    associatedtype EventContext = Void
    associatedtype EffectContext
    associatedtype Input
    associatedtype State: Equatable
    associatedtype Effect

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
