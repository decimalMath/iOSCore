//
//  SQLMachine.swift
//  Core
//
//  Created by 1Hyper Space on 4/12/21.
//

import Foundation
import Combine

// We created a wrapper of the stateApp so we can have custom methods
// and other convenience variables
public class Repository<T: Equatable & Storable>: ObservableObject {
    let stateApp: StateApp<RepositoryApp<T>>
    let modelBuilder: ModelBuilder<T>
    let sqlStore: SQLStore<T>
    private var cancellables = Set<AnyCancellable>()
    var lastCacheOperation: Operation?

    // Initialize the LRUCache
    private let cache: LRUCache<Int, T>

    @discardableResult
    public func dispatch(_ event: RepositoryApp<T>.Input, callerFunction: String = #function) -> Operation {
        stateApp.dispatch(event, callerFunction)
    }

    public func fetch(at index: Int) -> T? {
        // Prepare a query to fetch the item at the specific index
        var query = stateApp.state.currentQuery ?? stateApp.helpers.modelBuilder.defaultQuery()
        query = query.set(page: Page(start: index, count: 1))
        // We need to pass the :with: to not alter the current page
        guard let statement = sqlStore.prepare(query.sql()),
              let items = try? modelBuilder.createObjects(stmt: statement),
              let item = items.first else {
            return nil
        }

        // Add the item to the cache
        cache.set(index, value: item)

        return item
    }

    public func getOne(id: UUID) -> T? {
        let query = stateApp.helpers.modelBuilder.defaultQuery().addFilter(expression: "id == \"\(id)\"")
        return getAll(with: query).first
    }

    public func getAll(with query: Query<T>) -> [T] {
        guard stateApp.state.dbExists == true else {
            fatalError("DB Doesn't exist")
        }

        guard let statement = stateApp.helpers.sqlStore.prepare(query.sql()),
              let items = try? stateApp.helpers.modelBuilder.createObjects(stmt: statement)
        else {
            return []
        }

        return items
    }

    init(freshStart: Bool = false) {
        guard let _sqlStore = SQLStore<T>(freshStart: freshStart) else {
            fatalError("Can't create store for \(type(of: T.self))")
        }
        sqlStore = _sqlStore
        modelBuilder = ModelBuilder<T>()

        cache = LRUCache(capacity: Constants.cacheSize)

        stateApp = StateApp<RepositoryApp<T>>(
            .init(
                dbExists: sqlStore.execute(modelBuilder.existsSQL())
            ),
            helpers: RepositoryApp<T>.Helpers(
                sqlStore: sqlStore,
                modelBuilder: modelBuilder,
                cache: cache
            )
        )

        stateApp.dispatch(.set(query: ModelBuilder().defaultQuery()))

        // Observe state changes and notify SwiftUI
        // This helps to pick up changes on the observability
        // on the array conformance
        stateApp.lastProcessedInputPublisher()
            .receive(on: RunLoop.main)
            .sink { [weak self] lastInput in
                switch lastInput {
                case .setCache(_, _):
                    self?.cache.clear()
                    self?.objectWillChange.send()
                default:
                    break
                }
            }
            .store(in: &cancellables)
    }
}

extension Repository {
    public func getAggregated(with query: AggregatedQuery<T>) -> [AggregatedResult] {
        guard stateApp.state.dbExists == true else {
            fatalError("DB Doesn't exist")
        }

        guard let statement = sqlStore.prepare(query.sql()) else {
            return []
        }

        var results: [AggregatedResult] = []

        while let row = statement.next() {
            var values: [String: SQLValue] = [:]

            // Extract column names and values
            for (columnIndex, _) in row.enumerated() {
                let value = row[columnIndex]
                values[statement.columnNames[columnIndex]] = SQLValue(from: value)
            }

            results.append(AggregatedResult(values: values))
        }

        return results
    }

    // Convenience method for single result aggregations
    public func getSingleAggregated(with query: AggregatedQuery<T>) -> AggregatedResult? {
        return getAggregated(with: query).first
    }

    public func countGroupedBy(
        field: T.IndexedFields,
        where whereClause: ((AggregatedQuery<T>) -> AggregatedQuery<T>)? = nil
    ) -> [AggregatedResult] where T: Indexable {
        let query = modelBuilder.aggregatedQuery()
            // First add the field itself to select
            .addSelect(field: field)
            // Then add the group by
            .addGroupBy(field: field)
            // Then add the count
            .addCount(field: .init(stringValue: "id")!, alias: "total_count")
            .addSortByAggregate(alias: "total_count", direction: "DESC")

        let finalQuery = whereClause?(query) ?? query
        return getAggregated(with: finalQuery)
    }

}


// MARK: - Repository Extension

extension Repository: RandomAccessCollection where T: Equatable & Storable & Identifiable {
    public typealias Index = Int
    public typealias Element = T

    public var startIndex: Int {
        return 0
    }

    public var endIndex: Int {
        // If we're loading, return 0 to prevent access
        guard stateApp.state.itemsLoaded else { return 0 }

        return stateApp.state.totalCount
    }

    public subscript(position: Int) -> T {
        get {
            if let item = cache.get(position) {
                return item
            } else if let item = fetch(at: position) {
                lastCacheOperation?.cancel()
                lastCacheOperation = dispatch(.touchCache(index: position))
                return item
            } else {
                fatalError("Item at index \(position) is not available")
            }
        }
    }

    public func index(after i: Int) -> Int {
        return i + 1
    }

    public func index(before i: Int) -> Int {
        return i - 1
    }

    public func distance(from start: Int, to end: Int) -> Int {
        return end - start
    }

    public func index(_ i: Int, offsetBy distance: Int) -> Int {
        return i + distance
    }
}

public enum RepositoryApp<T: Equatable & Storable>: AnyStateApp {    
    public struct Helpers {
        let sqlStore: SQLStore<T>
        let modelBuilder: ModelBuilder<T>
        let cache: LRUCache<Int, T>
    }

    public enum Input {
        case dbInitialized(items: [T])
        case add(items: [T])
        case remove(items: [T])
        case setCache(query: Query<T>, totalCount: Int)
        case noData
        case updateCacheItems(items: [T], query: Query<T>) // Doesn't update state
        case touchCache(index: Int)
        case reloadItems
        case set(query: Query<T>)
    }

    public struct State: Equatable, Codable {
        var itemsLoaded = false
        var totalCount: Int = 0
        var currentQuery: Query<T>?
        var dbExists: Bool = false
    }

    public enum Effect: Equatable {
        case initialize(items: [T])
        case reloadCache
        case refreshCache(page: Page)
        case addToDB(items: [T])
        case removeFromDB(items: [T])
    }

    public static func initialState() -> State {
        return State()
    }

    public static func handle(event: Input, with state: State, and helpers: Helpers) -> Next<State, Effect> {
        print("◦ EVENT: \(String(describing: self) + "." + String(describing: event).prefix(100))")
        var state = state

        switch event {
        case .dbInitialized(let items):
            state.dbExists = true
            return .init(state: state, effects: [.addToDB(items: items)])
        case .add(let items):
            guard state.dbExists else {
                return .with(.initialize(items: items))
            }
            return .with(.addToDB(items: items))
        case .remove(let items):
            helpers.cache.clear()
            state.itemsLoaded = false
            return .init(state: state, effects: [.removeFromDB(items: items)])
        case .touchCache(let index):
            return .with(.refreshCache(page: .around(index)))
        case .reloadItems:
            state.itemsLoaded = false
            return .init(state: state, effects: [.reloadCache])
        case .set(query: let query):
            var state = state
            state.currentQuery = query
            state.itemsLoaded = false
            return .init(state: state, effects: [.reloadCache])
        case .setCache(let query, let totalCount):
            state.totalCount = totalCount
            state.itemsLoaded = true
            state.currentQuery = query
            return .update(state: state)
        case .noData:
            state.totalCount = 0
            state.itemsLoaded = true
            return .update(state: state)
        case .updateCacheItems(let items, let query):
            if query.page == nil {
                print("WARN: Page should be available")
            }
            let startIndex = query.page?.start ?? 0
            print("Caching \(items.count) items starting at index: \(startIndex)")
            for (offset, item) in items.enumerated() {
                let index = startIndex + offset
                helpers.cache.set(index, value: item)
            }
            return .none
        }
    }

    public static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Helpers>) {
        print("  ▉ Effect: \(String(describing: effect).prefix(100))")
        switch effect {
        case .reloadCache:
            guard
                let query = state.currentQuery,
                let count: Int64 = app.helpers.sqlStore.scalar(using: query.sqlCount)
            else {
                app.dispatch(event: .noData)
                return
            }
            app.dispatch(event: .setCache(query: query, totalCount: Int(count)))
        case .refreshCache(let page):
            guard
                var query = state.currentQuery?.set(page: page),
                let statement = app.helpers.sqlStore.prepare(query.sql()),
                let items = try? app.helpers.modelBuilder.createObjects(stmt: statement)
            else {
                return
            }
            query.page = page
            app.dispatch(event: .updateCacheItems(items: items, query: query))

        case .initialize(let items):
            // FIX: The reason we initialize the DB with values is that
            // reflection doesn't work with static types
            guard let firstItem = items.first else { return }
            [
                app.helpers.modelBuilder.createSQL(for: firstItem),
                app.helpers.modelBuilder.createFTSSQL(for: firstItem),
            ].forEach { queryString in
                app.helpers.sqlStore.execute(queryString)
            }

            guard app.helpers.sqlStore.execute(app.helpers.modelBuilder.existsSQL()) else {
                fatalError("DB non existent (should've been created or been already available)")
            }
            app.dispatch(event: .dbInitialized(items: items))

        case .addToDB(let items):
            app.helpers.sqlStore.transaction(sqlStatements: items.flatMap {
                app.helpers.modelBuilder.addItem($0)
            })
            app.dispatch(event: .reloadItems)
        case .removeFromDB(let items):
            app.helpers.sqlStore.transaction(sqlStatements: items.flatMap {
                app.helpers.modelBuilder.delete(item: $0)
            })
            app.dispatch(event: .reloadItems)
        }
    }
}
