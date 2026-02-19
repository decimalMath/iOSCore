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
    associatedtype StreamIn = Never
    associatedtype State: Equatable
    associatedtype Effect
    associatedtype StreamOut = Never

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

    static func setupStreaming(
        inputChannel: Channel<StreamIn>,
        outputChannel: Channel<StreamOut>,
        with state: State,
        and context: EffectContext
    )

    static func needsStreaming(_ state: State) -> Bool
}

public extension AnyStateApp {
    static func needsStreaming(_ state: State) -> Bool {
        return false
    }

    static func setupStreaming(
        inputChannel: Channel<StreamIn>,
        outputChannel: Channel<StreamOut>,
        with state: State,
        and context: EffectContext
    ) {
        return
    }
}

public extension AnyStateApp where EventContext == Void {
    static func handle(
        event: Input,
        with state: State,
        and context: Void
    ) -> Next<State, Effect> {
        handle(event: event, with: state)
    }

    static func handle(
        event: Input,
        with state: State
    ) -> Next<State, Effect> {
        fatalError("Must implement handle(event:with:) or handle(event:with:and:)")
    }
}

protocol AnyStateAppContainer {
    var streamInType: Any.Type { get }
    var streamOutType: Any.Type { get }
    var name: String { get }

    func getInputChannel() -> Any?
    func getOutputChannel() -> Any?
}

class StateAppContainer<A: AnyStateApp>: AnyStateAppContainer {
    private let stateApp: StateApp<A>
    let name: String

    init(stateApp: StateApp<A>, name: String) {
        self.stateApp = stateApp
        self.name = name
    }

    var streamInType: Any.Type {
        return A.StreamIn.self
    }

    var streamOutType: Any.Type {
        return A.StreamOut.self
    }

    func getInputChannel() -> Any? {
        return stateApp.inputChannel
    }

    func getOutputChannel() -> Any? {
        return stateApp.outputChannelPublisher()
    }
}

struct StateMachineMetadata {
    let name: String
    let inputType: String
    let outputType: String
}
