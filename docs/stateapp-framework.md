# StateApp Framework

## Overview

StateApp is a custom unidirectional state machine runtime inspired by Elm, Redux, and MVI. It enforces a strict separation between pure state transitions and impure side effects, with the compiler as the enforcement mechanism.

The framework has three layers:

1. **Declaration** — state machines are declared as `enum`s or `struct`s conforming to `AnyStateApp`. They are never instantiated; they act as namespaces.
2. **Runtime** — `StateApp<A>` is the generic engine that drives any `AnyStateApp` conformer, managing threading, state, and effects.
3. **Composition** — `CoordinatorStateApp` wires multiple `StateApp` instances together, and domain wrappers like `Repository<T>` add caching and API sugar on top.

## Core Types

### `AnyStateApp` Protocol

```swift
public protocol AnyStateApp {
    associatedtype EventContext = Void   // Pure: available in handle(event:)
    associatedtype EffectContext          // Impure: available in handle(effect:)
    associatedtype Input
    associatedtype State: Equatable
    associatedtype Effect
    associatedtype StreamIn = Never
    associatedtype StreamOut = Never

    static func initialState() -> State

    static func handle(
        event: Input,
        with state: State,
        and context: EventContext
    ) -> Next<State, Effect>

    static func handle(
        effect: Effect,
        with state: State,
        on app: AnyDispatch<Input, EffectContext>
    )
}
```

### `Next<State, Effect>`

A value type (struct) returned by the pure event handler. Contains an optional new state and a list of effect descriptors:

```swift
public struct Next<State, Effect> {
    let state: State?       // nil = no state change
    let effects: [Effect]   // effect descriptors to execute
}
```

Convenience constructors: `.update(state:)`, `.with(effects...)`, `.none`.

### `AnyDispatch<T, H>`

Passed to effect handlers. Provides `dispatch(event:)` to enqueue new events and `context` to access the `EffectContext` (live services).

## Declaration Pattern

State machines are declared as **enums** (or structs) — they serve as namespaces grouping the associated types and static methods. They are never instantiated as objects.

```swift
enum SentimentAnalysisApp: AnyStateApp {
    struct EffectContext { ... }
    enum Input { ... }
    struct State: Equatable { ... }
    enum Effect { ... }

    static func handle(event:with:) -> Next<State, Effect> { ... }
    static func handle(effect:with:on:) { ... }
}
```

The runtime is always `StateApp<SomeApp>`:

```swift
let sentimentApp = StateApp<SentimentAnalysisApp>(
    .init(),
    effectContext: SentimentAnalysisApp.EffectContext(...)
)
```

## Purity Guarantee

The framework enforces purity of `handle(event:)` at the type level through the `EventContext` / `EffectContext` split:

- **`EventContext`** is passed to the event handler. It should contain only pure, read-only value types (query builders, configuration). Apps that need no context at all use the default `EventContext = Void` and implement `handle(event:with:)` (two-argument form).
- **`EffectContext`** is passed to the effect handler via `AnyDispatch.helpers`. It carries live services, repositories, and anything that performs I/O.

Since `handle(event:)` cannot see `EffectContext`, it physically cannot call `dispatch()` on repositories or perform network requests. This is enforced by the compiler, not by convention.

### What goes where

| Location | Has access to | Can do |
|----------|--------------|--------|
| `handle(event:)` | `State`, `EventContext` | Return new state + effect descriptors |
| `handle(effect:)` | `State` (snapshot), `EffectContext`, `dispatch()` | I/O, network calls, database writes, dispatch new events |

### Example: ChatStateApp

```swift
enum ChatStateApp: AnyStateApp {
    struct EventContext {
        let conversationQueryBuilder: ModelBuilder<MessageThread>
        let messageQueryBuilder: ModelBuilder<Message>
    }

    struct EffectContext {
        let conversationRepository: Repository<MessageThread>
        let messageRepository: Repository<Message>
        let sentimentApp: StateApp<SentimentAnalysisApp>
    }

    // Pure — builds a query descriptor using EventContext, returns it as an effect
    static func handle(event: Input, with state: State, and context: EventContext) -> Next<State, Effect> {
        switch event {
        case .loadConversations:
            let query = context.conversationQueryBuilder
                .defaultQuery()
                .addSort(field: .timestamp, expression: "DESC")
            return .with(.setConversationQuery(query))
        // ...
        }
    }

    // Impure — dispatches the query to the live repository
    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, EffectContext>) {
        switch effect {
        case .setConversationQuery(let query):
            app.context.conversationRepository.dispatch(.set(query: query))
        // ...
        }
    }
}
```

## Threading Model

Each `StateApp` instance manages two `OperationQueue`s:

- **`eventOperationQueue`** — `maxConcurrentOperationCount = 1` (serial). All events are processed one at a time. State transitions are atomic and ordered.
- **`effectsOperationQueue`** — `maxConcurrentOperationCount = 5` (parallel). Effects run concurrently since they are independent side-effect executions.

State mutation happens inside `process(event:)` which uses `queue.sync { ... }` (default: `DispatchQueue.main`) to ensure `@Published` state updates reach the main thread for SwiftUI.

### State Diffing

`State` is required to be `Equatable`. The runtime skips `@Published` updates when the new state equals the old:

```swift
if let newState = next.state, newState != self.state {
    self.state = newState
}
```

This avoids unnecessary SwiftUI re-renders.

### Effect Lifecycle and Cancellation

1. An `EventOperation` runs on the serial queue, calling `process(event:)`.
2. The returned effects are wrapped in `EffectOperation`s and added to the parallel queue.
3. Each `EffectOperation` holds a reference to its parent `EventOperation`.
4. If the parent event is cancelled (via `Operation.cancel()`), all its spawned effects check `eventOperation.isCancelled` and bail out.

This enables debouncing: cancelling the previous `dispatch()` return value before dispatching a new event prevents stale effects from executing.

## Composition

### CoordinatorStateApp

Connects multiple `StateApp` instances by observing one app's processed inputs and transforming them into another app's inputs:

```swift
coordinator.connect(
    sourceApp: messageStateApp,
    targetApp: chatStateApp
) { input in
    switch input {
    case .setCache(_, _): return .conversationLoaded
    case .noData:         return .addSampleData
    default:              return nil
    }
}
```

### Repository Wrapper

`Repository<T>` wraps `StateApp<RepositoryApp<T>>` to add domain-specific behavior that doesn't belong in the state machine:

- **ID-based caching** (`[T.ID: T]` + `[Int: T.ID]`)
- **Scroll direction detection** for smart prefetching
- **`RandomAccessCollection` conformance** for direct use in SwiftUI lists

`RepositoryApp` itself is a pure state machine with `EventContext = Void` — its event handler only does state transitions. All database I/O lives in effects.

### Channel

`Channel<T>` bridges Combine publishers to `AsyncStream` for streaming scenarios (e.g., real-time data feeds between state machines).

## App Assembly (Main.swift)

```swift
// 1. Create repositories (each internally creates StateApp<RepositoryApp<T>>)
let conversationRepository = Repository<MessageThread>(freshStart: true)
let messageRepository = Repository<Message>(freshStart: true)

// 2. Create domain state apps with explicit context separation
let sentimentApp = StateApp<SentimentAnalysisApp>(
    .init(),
    effectContext: SentimentAnalysisApp.EffectContext(
        openAI: openAI,
        messageRepository: messageRepository,
        conversationRepository: conversationRepository
    )
)

let chatApp = StateApp<ChatStateApp>(
    .init(),
    eventContext: ChatStateApp.EventContext(
        conversationQueryBuilder: conversationRepository.modelBuilder,
        messageQueryBuilder: messageRepository.modelBuilder
    ),
    effectContext: ChatStateApp.EffectContext(
        conversationRepository: conversationRepository,
        messageRepository: messageRepository,
        sentimentApp: sentimentApp
    )
)

// 3. Wire via coordinator
let coordinator = CoordinatorChatStateApp(
    chatStateApp: chatApp,
    conversationStateApp: conversationRepository.stateApp,
    messageStateApp: messageRepository.stateApp,
    sentimentStateApp: sentimentApp
)

// 4. Inject into SwiftUI
ConversationListView(...)
    .environmentObject(chatApp)
```

## State Machines in the Codebase

| File | Declaration | EventContext | EffectContext | Purpose |
|------|-------------|-------------|--------------|---------|
| `Repository.swift` | `enum RepositoryApp<T>` | `Void` | sqlStore, modelBuilder | Generic CRUD + query + pagination |
| `ChatStateApp.swift` | `enum ChatStateApp` | Query builders | Repositories, sentiment app | Conversation selection, messaging |
| `SentimentAnalysisApp.swift` | `enum SentimentAnalysisApp` | `Void` | OpenAI, repositories | AI analysis pipeline |
| `EmailStateApp.swift` | `struct EmailStateApp` | `Void` | Email service, repository | IMAP connection + fetch |
| `CoordinatorChatStateApp.swift` | `class CoordinatorChatStateApp` | — | — | Wires chat, messages, sentiment |
