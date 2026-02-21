//
//  Query.swift
//  Core
//
//  Created by 1Hyper Space on 4/12/21.
//

import Foundation

/// ModelBuilder is now library-agnostic
/// - Schema generation delegated to SQLiteSchemaBuilder (in Abstractions/)
/// - Object mapping uses the Row protocol instead of Statement
public class ModelBuilder<S: Storable> {

    private let tableName: String
    private let searchTableName: String
    private let schemaBuilder: SQLiteSchemaBuilder<S>
    private let objectMapper: GenericObjectMapper<S>

    public init() {
        self.tableName = "content_\(S.versionedName)"
        self.searchTableName = "search_\(S.versionedName)"
        self.schemaBuilder = SQLiteSchemaBuilder<S>()
        self.objectMapper = GenericObjectMapper<S>()
    }

    // MARK: - Query Factories
    
    public func defaultQuery() -> Query<S> {
        Query(itemName: tableName).set(page: Page())
    }

    public func searchQuery() -> Query<S> {
        Query(itemName: searchTableName).set(page: Page())
    }

    public func aggregatedQuery() -> AggregatedQuery<S> {
        AggregatedQuery(itemName: tableName)
    }

    // MARK: - Schema Generation (delegated to SQLiteSchemaBuilder)
    
    public func existsSQL() -> String {
        schemaBuilder.existsSQL()
    }

    public func createSQL(for item: S) -> String {
        schemaBuilder.createTableSQL(reflecting: item)
    }

    public func createFTSSQL(for item: S) -> String {
        schemaBuilder.createSearchTableSQL(reflecting: item)
    }

    // MARK: - Item Operations (delegated to SQLiteSchemaBuilder)
    
    public func addItem(_ item: S) -> [String] {
        [
            schemaBuilder.insertSQL(for: item),
            schemaBuilder.insertSearchSQL(for: item)
        ]
    }

    public func delete(item: S) -> [String] {
        [
            schemaBuilder.deleteSQL(for: item),
            schemaBuilder.deleteSearchSQL(for: item)
        ]
    }
    
    // MARK: - Index Creation (for cursor pagination performance)
    
    /// SQL statements to create indexes on all IndexedFields
    public func createIndexesSQL() -> [String] {
        schemaBuilder.createIndexesSQL()
    }

    // MARK: - Object Mapping (uses ResultSet abstraction)
    
    public func createObjects(results: ResultSet) throws -> [S] {
        try objectMapper.map(results: results)
    }
}
