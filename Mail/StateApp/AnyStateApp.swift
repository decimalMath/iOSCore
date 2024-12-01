//
//  AnyStateApp.swift
//  Core
//
//  Created by 1Hyper Space on 4/9/21.
//

import Foundation

public struct AnyDispatch<T, H> {
    private let closure: (T) -> Operation
    let helpers: H
    init(closure: @escaping (T) -> Operation, helpers: H) {
        self.closure = closure
        self.helpers = helpers
    }

    @discardableResult
    func dispatch(event: T) -> Operation {
        closure(event)
    }
}

public class Next<State, Effect> {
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
    associatedtype Helpers
    associatedtype Input
    associatedtype StreamIn = Never   // Streaming data input
    associatedtype State
    associatedtype Effect
    associatedtype StreamOut = Never // Represents streaming outputs

    // Initial state
    static func initialState() -> State

    // Handle discrete input events
    static func handle(
        event: Input,
        with state: State,
        and helpers: Helpers
    ) -> Next<State, Effect>

    // Handle side effects
    static func handle(
        effect: Effect,
        with state: State,
        on app: AnyDispatch<Self.Input, Self.Helpers>
    )

    // Optional: Set up streaming input/output behavior
    static func setupStreaming(
        inputChannel: Channel<StreamIn>,
        outputChannel: Channel<StreamOut>,
        with state: State,
        and helpers: Helpers
    )

    // Determine if the state requires streaming
    static func needsStreaming(_ state: State) -> Bool
}

public extension AnyStateApp {
    // Default implementation
    static func needsStreaming(_ state: State) -> Bool {
        return false // Default: no input requires streaming
    }

    static func setupStreaming(
        inputChannel: Channel<StreamIn>,
        outputChannel: Channel<StreamOut>,
        with state: State,
        and helpers: Helpers
    ) {
        return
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
