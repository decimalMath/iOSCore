# iOSCore Modernization Plan: Observation + AsyncStream

Replace **Combine + ObservableObject** with **Observation + AsyncStream**. Keep the core event/effect architecture unchanged.

**Platform scope:** The framework (StateApp, Storage) must remain **platform-agnostic**. No UIKit, SwiftUI, or Apple-only APIs. The Mail demo app is iOS-specific.

---

## What Changes

| Layer | Current | New |
|-------|---------|-----|
| State reactivity | `ObservableObject` + `@Published` | `@Observable` |
| Composition | `PassthroughSubject` + Combine `sink` | `AsyncStream` |
| Thread safety | `@unchecked Sendable` on Operations | `Sendable` conformances, clean up unchecked |
| Repository observation | `ObservableObject` + `objectWillChange.send()` | `@Observable` (automatic tracking) |
| Repository Combine subscription | `.lastProcessedInputPublisher().sink { }` | `for await` on `AsyncStream` |

## What Stays

| Layer | Mechanism | Why |
|-------|-----------|-----|
| Event serialization | `OperationQueue(maxConcurrentOperationCount: 1)` | Works. Serial by construction. Cross-platform. |
| State mutation sync | `DispatchQueue.sync` | Proven. No reason to change. |
| Effect execution | `OperationQueue(maxConcurrentOperationCount: 5)` | Concurrent effects, non-blocking on event loop. |
| Effect handlers | **Synchronous** | Strict. Framework controls threading, not the conformer. |
| `dispatch` return type | `Operation` | Full lifecycle: `cancel()`, `isCancelled`, `isFinished`. |
| `EventOperation` / `EffectOperation` | Operation subclasses | Effect checks parent event cancellation. Well-understood pattern. |
| `AnyDispatch` | Returns `Operation`, carries context | No reason to change. |

---

## Goals

1. **Platform-agnostic core** — StateApp and Storage run on any Swift target (iOS, macOS, Linux).
2. **Fine-grained observation** — `@Observable` replaces coarse `ObservableObject`.
3. **Remove Combine** — Replace with `AsyncStream` for composition. Lighter, cross-platform.
4. **Compiler-enforced safety** — `Sendable` on types crossing queue boundaries. Remove `@unchecked Sendable`.
5. **Keep the core strict** — Effect handlers stay synchronous. The framework owns the threading model.

---

## Proposed Changes

### 1. `StateApp` — `@Observable` replaces `ObservableObject`

**Before:**
```swift
public class StateApp<A: AnyStateApp>: ObservableObject {
    @Published public private(set) var state: A.State
    private let lastProcessedInputSubject = PassthroughSubject<A.Input, Never>()
    private var subscriptions = Set<AnyCancellable>()
    // ...
}
```

**After:**
```swift
@Observable
public final class StateApp<A: AnyStateApp> {
    public private(set) var state: A.State
    private var processedContinuation: AsyncStream<A.Input>.Continuation?
    private var forwardTasks: [Task<Void, Never>] = []
    // ... OperationQueues, DispatchQueue, Operations — unchanged
}
```

- `@Published` → gone. `@Observable` tracks property mutations automatically.
- `PassthroughSubject` → `AsyncStream<A.Input>.Continuation`. Yields after processing.
- `Set<AnyCancellable>` → `[Task<Void, Never>]` for forward tasks.
- `lastProcessedInputPublisher()` → `events()` returning `AsyncStream<A.Input>`.
- Everything else — `dispatch`, `process`, `EventOperation`, `EffectOperation`, queues — **unchanged**.

### 2. Composition — `AsyncStream` replaces Combine

**Before:**
```swift
public func forward<B: AnyStateApp>(
    to target: StateApp<B>,
    transform: @escaping (A.Input) -> B.Input?
) {
    self.lastProcessedInputPublisher()
        .compactMap { transform($0) }
        .sink { [weak target] input in target?.dispatch(input, "forward") }
        .store(in: &self.subscriptions)
}
```

**After:**
```swift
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
```

- Combine subscription → `for await` on `AsyncStream`.
- `AnyCancellable` storage → `Task` held in `forwardTasks`, cancelled in `deinit`.
- Stream terminates when source finishes continuation in `deinit`.

### 3. Event stream — `AsyncStream` replaces `PassthroughSubject`

**Before:**
```swift
private let lastProcessedInputSubject = PassthroughSubject<A.Input, Never>()

// In process(event:):
self.lastProcessedInputSubject.send(event)

// Public API:
public func lastProcessedInputPublisher() -> AnyPublisher<A.Input, Never> {
    lastProcessedInputSubject.eraseToAnyPublisher()
}
```

**After:**
```swift
private var processedContinuation: AsyncStream<A.Input>.Continuation?
private let _events: AsyncStream<A.Input>

// In init:
let (stream, continuation) = AsyncStream<A.Input>.makeStream()
self._events = stream
self.processedContinuation = continuation

// In process(event:):
self.processedContinuation?.yield(event)

// Public API:
public func events() -> AsyncStream<A.Input> { _events }

// In deinit:
processedContinuation?.finish()
forwardTasks.forEach { $0.cancel() }
```

### 4. `Sendable` conformances

**Before:**
```swift
public protocol AnyStateApp {
    associatedtype Input
    associatedtype State: Equatable
    associatedtype Effect
    // ...
}
```

**After:**
```swift
public protocol AnyStateApp {
    associatedtype Input: Sendable
    associatedtype State: Equatable & Sendable
    associatedtype Effect: Sendable
    // ...
}
```

- `Input`, `State`, `Effect` gain `Sendable` — compiler verifies safety across queue boundaries.
- `Next<State, Effect>` gains `Sendable`.
- Goal: remove `@unchecked Sendable` from `EventOperation` and `EffectOperation` by making the types they hold properly `Sendable`.

### 5. Repository — `@Observable` replaces `ObservableObject`

**Before:**
```swift
public class Repository<T: Equatable & Storable>: ObservableObject {
    private var cancellables = Set<AnyCancellable>()
    // ...
    init(...) {
        stateApp.lastProcessedInputPublisher()
            .receive(on: RunLoop.main)
            .sink { [weak self] lastInput in
                // ... cache management ...
                self.objectWillChange.send()
            }
            .store(in: &cancellables)
    }
}
```

**After:**
```swift
@Observable
public final class Repository<T: Equatable & Storable> {
    private var eventListenerTask: Task<Void, Never>?
    // ...
    init(...) {
        eventListenerTask = Task { [weak self] in
            for await event in stateApp.events() {
                guard let self else { break }
                switch event {
                case .setCache(let query, _):
                    clearIndexMappings()
                    warmCache(query: query)
                case .cacheItems(let items, let startIndex):
                    cacheItems(items, startingAt: startIndex)
                    evictDistantItems(from: startIndex + items.count / 2)
                case .itemsChanged:
                    clearCache()
                default:
                    break
                }
            }
        }
    }
}
```

- `ObservableObject` → `@Observable`. No `objectWillChange.send()` — tracked automatically.
- Combine subscription → `for await` on `stateApp.events()`.
- `.receive(on: RunLoop.main)` → gone (platform-agnostic).
- `NSLock` → can be removed; cache operations run sequentially in the single listener task.

---

## Files Changed

| File | Change |
|------|--------|
| `Sources/StateApp/AnyStateApp.swift` | `Sendable` on associated types; `Next` gains `Sendable` |
| `Sources/StateApp/StateApp.swift` | `@Observable`; `AsyncStream` replaces `PassthroughSubject`; `forward(to:)` uses `AsyncStream`; queues/Operations unchanged |
| `Sources/Storage/Repository.swift` | `@Observable`; `AsyncStream` replaces Combine subscription; remove NSLock |
| `Mail/` (demo app) | Update to new observation API |
| `Tests/StorageTests/` | Minimal changes — core dispatch/Operation API unchanged |

---

## Migration Strategy

Replace in-place. Breaking change; bump major version.

Order of work:
1. `AnyStateApp.swift` — add `Sendable` to associated types and `Next`.
2. `StateApp.swift` — `@Observable`, replace `PassthroughSubject` with `AsyncStream`, update `forward(to:)`.
3. `Repository.swift` — `@Observable`, replace Combine subscription with `AsyncStream`, remove NSLock.
4. Clean up `@unchecked Sendable` on Operation subclasses.
5. Tests — update for `@Observable`; dispatch/Operation API unchanged so most tests are unaffected.
6. Mail demo — update to new observation API.

---

## What This Doesn't Do

- **Effect handlers stay synchronous.** This is intentional. The framework controls threading; conformers don't get to suspend arbitrarily.
- **OperationQueue stays.** It works, gives `Operation` lifecycle, and is cross-platform.
- **`dispatch` still returns `Operation`.** Full cancel/finished/executing state, no replacement needed.
- **`AnyDispatch` unchanged.** Returns `Operation`, carries context.
- **No actors.** The OperationQueue + DispatchQueue combination already provides serialization. Adding actors would duplicate it.

---

## Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Observation | **`@Observable`** | Fine-grained tracking. Replaces coarse `@Published`. |
| Composition | **`AsyncStream`** | Replaces Combine. Lighter, platform-agnostic. |
| Effect handlers | **Stay synchronous** | Strict. Framework owns threading. Conformers can't suspend. |
| Event/effect queues | **Keep `OperationQueue`** | Works. Gives `Operation` lifecycle. Cross-platform. |
| `dispatch` return | **Keep `Operation`** | `cancel()`, `isCancelled`, `isFinished` — proven API. |
| Sendable | **Add to `Input`, `State`, `Effect`** | Compiler-enforced safety. Goal: remove `@unchecked Sendable`. |
| MainActor | **Not in framework** | Platform-agnostic. Apps add MainActor in their layer. |

---

## Requirements

- **Swift 5.9+** — Observation framework.
- **Platform-agnostic** — StateApp and Storage target any Swift platform. No UIKit/SwiftUI/AppKit.
- **Demo app (Mail)** — iOS-specific; uses SwiftUI and MainActor as needed.

---

## References

- [Observation framework](https://developer.apple.com/documentation/observation)
- [AsyncStream](https://developer.apple.com/documentation/swift/asyncstream)
- Existing: `docs/stateapp-framework.md`, `docs/repository-abstraction-layer.md`
