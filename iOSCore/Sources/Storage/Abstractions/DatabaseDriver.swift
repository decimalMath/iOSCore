//
//  DatabaseDriver.swift
//  Mail
//
//  Database abstraction layer - decouples repository from specific DB implementations
//

import Foundation

// MARK: - Row Abstraction

/// A single row returned from a query - abstracts away Statement/cursor details
public protocol Row {
    /// Get a value by column name
    subscript(column: String) -> Any? { get }
    
    /// Get a value by column index
    subscript(index: Int) -> Any? { get }
    
    /// All column names in this row
    var columnNames: [String] { get }
}

// MARK: - Result Set Abstraction

/// An iterable result set - replaces direct Statement usage
public protocol ResultSet: Sequence where Element == Row {
    var columnNames: [String] { get }
}

// MARK: - Database Driver Protocol

/// Abstract database connection - the main abstraction point
public protocol DatabaseDriver {
    
    /// Execute a query that returns rows (SELECT)
    func query(_ sql: String) -> ResultSet?
    
    /// Execute a statement that doesn't return rows (INSERT, UPDATE, DELETE, CREATE)
    @discardableResult
    func execute(_ sql: String) -> Bool
    
    /// Execute multiple statements in a transaction
    @discardableResult
    func transaction(_ statements: [String]) -> Bool
    
    /// Get a single scalar value (COUNT, etc.)
    func scalar<T>(_ sql: String) -> T?
}

// MARK: - Schema Builder Protocol

/// Abstracts schema generation - each DB implementation provides its own
public protocol SchemaBuilder {
    associatedtype Model: Storable
    
    /// SQL to check if table exists
    func existsSQL() -> String
    
    /// SQL to create the main content table
    func createTableSQL(reflecting sample: Model) -> String
    
    /// SQL to create full-text search table (optional)
    func createSearchTableSQL(reflecting sample: Model) -> String
    
    /// SQL to insert/replace an item
    func insertSQL(for item: Model) -> String
    
    /// SQL to delete an item
    func deleteSQL(for item: Model) -> String
}

// MARK: - Object Mapper Protocol

/// Maps rows to domain objects - library agnostic
public protocol ObjectMapper {
    associatedtype Model: Storable
    
    /// Convert a result set to an array of domain objects
    func map(results: ResultSet) throws -> [Model]
    
    /// Convert a single row to a domain object
    func map(row: Row) throws -> Model
}

