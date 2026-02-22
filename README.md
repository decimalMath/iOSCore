# iOSCore

A Swift package providing two libraries: **StateApp** (unidirectional state machine framework) and **Storage** (repository layer for large offline collections).

## Package Structure

```
iOSCore/
├── Sources/
│   ├── StateApp/     # Pure state machine runtime (zero dependencies)
│   └── Storage/      # Repository, SQLStore, ModelBuilder (depends on StateApp + SQLite.swift)
└── Tests/
    └── StorageTests/
```

## Adding to Your Project

```swift
// In Package.swift
dependencies: [
    .package(url: "https://github.com/decimalMath/iOSCore.git", branch: "main"),
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "StateApp", package: "iOSCore"),
            .product(name: "Storage", package: "iOSCore"),
        ]
    ),
]
```

## StateApp

A unidirectional state machine runtime inspired by Elm/Redux. See [docs/stateapp-framework.md](docs/stateapp-framework.md) for details.

> **Modernization plan:** A roadmap for adopting Swift Concurrency + Observation is documented in [docs/modernization-plan-swift-concurrency-observable.md](docs/modernization-plan-swift-concurrency-observable.md).

```swift
import StateApp

enum MyApp: AnyStateApp {
    enum Input { case load }
    struct State: Equatable { var loaded = false }
    enum Effect { case fetch }

    static func initialState() -> State { State() }
    static func handle(event: Input, with state: State, and _: Void) -> Next<State, Effect> {
        switch event {
        case .load: return .update(state: State(loaded: true))  // or .with(.fetch) for effects
        }
    }
    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Void>) {
        // Side effects go here; dispatch new events as needed
    }
}

let app = StateApp<MyApp>(.init(), effectContext: ())
app.dispatch(.load)
```

## Storage

Repository layer for storing codable objects in SQLite with caching, prefetching, and query support.

### Basic Usage

```swift
import Storage

struct Movie: Storable, Equatable {
    static var version: Int = 0
    let id: UUID
    let title: String
    let year: Int

    init(id: UUID = UUID(), title: String, year: Int) {
        self.id = id
        self.title = title
        self.year = year
    }

    enum IndexedFields: IndexableKeys { case title, year }
}

let repo = Repository<Movie>(freshStart: false)

// Add items
repo.dispatch(.add(items: [Movie(title: "Inception", year: 2010)]))

// Access via subscript (RandomAccessCollection)
let movie = repo[0]

// Or fetch by ID
let one = repo.getOne(id: someUUID)
```

### Query, Filter, Sort

```swift
// Get default query and customize
var query = repo.defaultQuery()
    .addSort(field: .year, expression: "DESC")
    .addFilter(expression: "title LIKE '%wind%'")

repo.dispatch(.set(query: query))

// After state updates, access via subscript
for i in 0..<repo.count {
    let movie = repo[i]
}
```

### Composition with StateApp

```swift
// Forward repository events to another state app
messageRepo.forward(to: chatApp) { input in
    switch input {
    case .setCache: return .conversationLoaded
    case .noData:   return .addSampleData
    default:        return nil
    }
}
```

## Demo App

The `Mail/` directory contains a demo app that uses both StateApp and Storage for a conversation/message UI. Build and run with Xcode.

## Requirements

- iOS 17+ / macOS 14+
- Swift 5.9+

## License

MIT. See LICENSE for details.
