//
//  SQLMachine.swift
//  Core
//
//  Created by 1Hyper Space on 4/12/21.
//

import Foundation
import Observation
import StateApp

@Observable
public final class Repository<T: Equatable & Storable> {
    @ObservationIgnored
    let stateApp: StateApp<RepositoryApp<T>>
    @ObservationIgnored
    let modelBuilder: ModelBuilder<T>
    @ObservationIgnored
    private let sqlStore: SQLStore<T>
    @ObservationIgnored
    private var eventListenerTask: Task<Void, Never>?
    @ObservationIgnored
    private var lastCacheOperation: Operation?

    // MARK: - ID-based Cache (stable across insertions/deletions)
    
    @ObservationIgnored
    private var itemCache: [T.ID: T] = [:]
    @ObservationIgnored
    private var indexToId: [Int: T.ID] = [:]
    @ObservationIgnored
    private var loadedRanges: Set<Int> = []
    
    // MARK: - Scroll Direction Tracking
    
    @ObservationIgnored
    private var lastAccessedIndex: Int = 0

    // MARK: - Public API

    public var repositoryState: RepositoryApp<T>.State {
        stateApp.state
    }

    public func defaultQuery() -> Query<T> {
        modelBuilder.defaultQuery()
    }

    public func forward<B: AnyStateApp>(
        to target: StateApp<B>,
        transform: @escaping @Sendable (RepositoryApp<T>.Input) -> B.Input?
    ) {
        stateApp.forward(to: target, transform: transform)
    }

    @discardableResult
    public func dispatch(_ event: RepositoryApp<T>.Input, callerFunction: String = #function) -> Operation {
        stateApp.dispatch(event, callerFunction)
    }

    public func fetch(at index: Int) -> T? {
        if let id = indexToId[index], let item = itemCache[id] {
            return item
        }
        
        var query = stateApp.state.currentQuery ?? stateApp.effectContext.modelBuilder.defaultQuery()
        query = query.set(page: Page(start: index, count: 1))
        
        guard let results = sqlStore.query(query.sql()),
              let items = try? modelBuilder.createObjects(results: results),
              let item = items.first else {
            return nil
        }

        itemCache[item.id] = item
        indexToId[index] = item.id
        loadedRanges.insert(index)

        return item
    }

    public func getOne(id: UUID) -> T? {
        if let item = itemCache[id as! T.ID] {
            return item
        }
        
        let query = stateApp.effectContext.modelBuilder.defaultQuery().addFilter(expression: "id == \"\(id)\"")
        return getAll(with: query).first
    }

    public func getAll(with query: Query<T>) -> [T] {
        guard stateApp.state.dbExists == true else {
            fatalError("DB Doesn't exist")
        }

        guard let results = stateApp.effectContext.sqlStore.query(query.sql()),
              let items = try? stateApp.effectContext.modelBuilder.createObjects(results: results)
        else {
            return []
        }

        return items
    }

    public init(freshStart: Bool = false) {
        guard let _sqlStore = SQLStore<T>(freshStart: freshStart) else {
            fatalError("Can't create store for \(type(of: T.self))")
        }
        sqlStore = _sqlStore
        modelBuilder = ModelBuilder<T>()

        stateApp = StateApp<RepositoryApp<T>>(
            .init(
                dbExists: sqlStore.execute(modelBuilder.existsSQL())
            ),
            effectContext: RepositoryApp<T>.EffectContext(
                sqlStore: sqlStore,
                modelBuilder: modelBuilder
            )
        )

        stateApp.dispatch(.set(query: ModelBuilder().defaultQuery()))

        eventListenerTask = Task { [weak self] in
            guard let self else { return }
            for await event in stateApp.events() {
                switch event {
                case .setCache(let query, _):
                    self.indexToId.removeAll()
                    self.loadedRanges.removeAll()
                    
                    let warmQuery = query.set(page: Page(start: 0, count: 50))
                    if let results = self.sqlStore.query(warmQuery.sql()),
                       let items = try? self.modelBuilder.createObjects(results: results) {
                        self.cacheItems(items, startingAt: 0)
                    }
                case .cacheItems(let items, let startIndex):
                    self.cacheItems(items, startingAt: startIndex)
                    let midIndex = startIndex + items.count / 2
                    self.evictDistantItems(from: midIndex)
                case .itemsChanged:
                    self.clearCache()
                default:
                    break
                }
            }
        }
    }
    
    // MARK: - Cache Management
    
    private func clearCache() {
        itemCache.removeAll()
        indexToId.removeAll()
        loadedRanges.removeAll()
    }
    
    private func cacheItems(_ items: [T], startingAt startIndex: Int) {
        for (offset, item) in items.enumerated() {
            let index = startIndex + offset
            itemCache[item.id] = item
            indexToId[index] = item.id
            loadedRanges.insert(index)
        }
    }
    
    private func evictDistantItems(from currentIndex: Int, keepCount: Int = 200) {
        guard indexToId.count > keepCount else { return }
        
        let sortedIndices = indexToId.keys.sorted { a, b in
            abs(a - currentIndex) > abs(b - currentIndex)
        }
        
        let toEvict = sortedIndices.prefix(indexToId.count - keepCount)
        for index in toEvict {
            if let id = indexToId[index] {
                itemCache.removeValue(forKey: id)
            }
            indexToId.removeValue(forKey: index)
            loadedRanges.remove(index)
        }
    }

    deinit {
        eventListenerTask?.cancel()
    }
}

extension Repository {
    public func getAggregated(with query: AggregatedQuery<T>) -> [AggregatedResult] {
        guard stateApp.state.dbExists == true else {
            fatalError("DB Doesn't exist")
        }

        guard let results = sqlStore.query(query.sql()) else {
            return []
        }

        var aggregatedResults: [AggregatedResult] = []

        for row in results {
            var values: [String: SQLValue] = [:]

            for (columnIndex, columnName) in results.columnNames.enumerated() {
                let value = row[columnIndex]
                values[columnName] = SQLValue(from: value)
            }

            aggregatedResults.append(AggregatedResult(values: values))
        }

        return aggregatedResults
    }

    public func getSingleAggregated(with query: AggregatedQuery<T>) -> AggregatedResult? {
        return getAggregated(with: query).first
    }

    public func countGroupedBy(
        field: T.IndexedFields,
        where whereClause: ((AggregatedQuery<T>) -> AggregatedQuery<T>)? = nil
    ) -> [AggregatedResult] where T: Indexable {
        let query = modelBuilder.aggregatedQuery()
            .addSelect(field: field)
            .addGroupBy(field: field)
            .addCount(field: .init(stringValue: "id")!, alias: "total_count")
            .addSortByAggregate(alias: "total_count", direction: "DESC")

        let finalQuery = whereClause?(query) ?? query
        return getAggregated(with: finalQuery)
    }
}


// MARK: - RandomAccessCollection

extension Repository: RandomAccessCollection where T: Equatable & Storable & Identifiable {
    public typealias Index = Int
    public typealias Element = T

    public var startIndex: Int {
        return 0
    }

    public var endIndex: Int {
        guard stateApp.state.itemsLoaded else { return 0 }
        return stateApp.state.totalCount
    }

    public subscript(position: Int) -> T {
        get {
            if let id = indexToId[position], let item = itemCache[id] {
                lastAccessedIndex = position
                return item
            }
            
            let direction: ScrollDirection = position > lastAccessedIndex ? .down : .up
            lastAccessedIndex = position
            
            if let item = fetch(at: position) {
                lastCacheOperation?.cancel()
                lastCacheOperation = dispatch(.prefetchAhead(index: position, direction: direction))
                return item
            } else {
                fatalError("Item at index \(position) is not available")
            }
        }
    }
    
    public enum ScrollDirection: Equatable, Codable, Sendable {
        case up, down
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

// MARK: - RepositoryApp State Machine

public enum RepositoryApp<T: Equatable & Storable>: AnyStateApp {
    public struct EffectContext: @unchecked Sendable {
        let sqlStore: SQLStore<T>
        let modelBuilder: ModelBuilder<T>
    }

    public enum Input: Sendable {
        case dbInitialized(items: [T])
        case add(items: [T])
        case remove(items: [T])
        case setCache(query: Query<T>, totalCount: Int)
        case noData
        case cacheItems(items: [T], startIndex: Int)
        case prefetchAhead(index: Int, direction: Repository<T>.ScrollDirection)
        case reloadItems
        case set(query: Query<T>)
        case itemsChanged
    }

    public struct State: Equatable, Codable, Sendable {
        public var itemsLoaded = false
        public var totalCount: Int = 0
        public var currentQuery: Query<T>?
        public var dbExists: Bool = false
        var useCursorPagination: Bool = false
    }

    public enum Effect: Equatable, Sendable {
        case initialize(items: [T])
        case reloadCache
        case prefetch(from: Int, direction: Repository<T>.ScrollDirection)
        case addToDB(items: [T])
        case removeFromDB(items: [T])
    }

    public static func initialState() -> State {
        return State()
    }

    public static func handle(event: Input, with state: State, and _: Void) -> Next<State, Effect> {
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
            state.itemsLoaded = false
            return .init(state: state, effects: [.removeFromDB(items: items)])
            
        case .prefetchAhead(let index, let direction):
            return .with(.prefetch(from: index, direction: direction))
            
        case .reloadItems:
            state.itemsLoaded = false
            return .init(state: state, effects: [.reloadCache])
            
        case .set(query: let query):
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
            
        case .cacheItems(_, _):
            return .none
            
        case .itemsChanged:
            return .none
        }
    }

    public static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, EffectContext>) {
        switch effect {
        case .reloadCache:
            guard state.dbExists, let query = state.currentQuery else {
                app.dispatch(event: .noData)
                return
            }
            
            let countSQL = state.useCursorPagination ? query.sqlEstimatedCount : query.sqlCount
            guard let count: Int64 = app.context.sqlStore.scalar(using: countSQL) else {
                app.dispatch(event: .noData)
                return
            }
            app.dispatch(event: .setCache(query: query, totalCount: Int(count)))
            
        case .prefetch(let index, let direction):
            guard var query = state.currentQuery else { return }
            
            let prefetchSize = 50
            let start: Int
            
            switch direction {
            case .down:
                start = index
            case .up:
                start = max(0, index - prefetchSize)
            }
            
            query = query.set(page: Page(start: start, count: prefetchSize))
            
            guard let results = app.context.sqlStore.query(query.sql()),
                  let items = try? app.context.modelBuilder.createObjects(results: results)
            else { return }
            
            app.dispatch(event: .cacheItems(items: items, startIndex: start))

        case .initialize(let items):
            guard let firstItem = items.first else { return }
            
            app.context.sqlStore.execute(app.context.modelBuilder.createSQL(for: firstItem))
            app.context.sqlStore.execute(app.context.modelBuilder.createFTSSQL(for: firstItem))
            
            app.context.modelBuilder.createIndexesSQL().forEach { sql in
                app.context.sqlStore.execute(sql)
            }

            guard app.context.sqlStore.execute(app.context.modelBuilder.existsSQL()) else {
                fatalError("DB non existent (should've been created or been already available)")
            }
            app.dispatch(event: .dbInitialized(items: items))

        case .addToDB(let items):
            app.context.sqlStore.transaction(sqlStatements: items.flatMap {
                app.context.modelBuilder.addItem($0)
            })
            app.dispatch(event: .itemsChanged)
            app.dispatch(event: .reloadItems)
            
        case .removeFromDB(let items):
            app.context.sqlStore.transaction(sqlStatements: items.flatMap {
                app.context.modelBuilder.delete(item: $0)
            })
            app.dispatch(event: .itemsChanged)
            app.dispatch(event: .reloadItems)
        }
    }
}
