//
//  MockDriver.swift
//  Mail
//
//  In-memory mock driver for testing - demonstrates the benefit of abstraction
//

import Foundation

// MARK: - Mock Row

public struct MockRow: Row {
    private let data: [String: Any?]
    public let columnNames: [String]
    
    public init(_ data: [String: Any?]) {
        self.data = data
        self.columnNames = Array(data.keys)
    }
    
    public subscript(column: String) -> Any? {
        data[column] ?? nil
    }
    
    public subscript(index: Int) -> Any? {
        guard index < columnNames.count else { return nil }
        return data[columnNames[index]] ?? nil
    }
}

// MARK: - Mock Result Set

public struct MockResultSet: ResultSet {
    public typealias Element = Row
    
    private let rows: [MockRow]
    public let columnNames: [String]
    
    public init(rows: [MockRow]) {
        self.rows = rows
        self.columnNames = rows.first?.columnNames ?? []
    }
    
    public func makeIterator() -> IndexingIterator<[Row]> {
        (rows as [Row]).makeIterator()
    }
}

// MARK: - Mock Driver

/// In-memory database driver for unit testing
/// No SQLite dependency - just stores data in memory
public class MockDriver: DatabaseDriver {
    
    // In-memory storage
    private var tables: [String: [[String: Any?]]] = [:]
    private var executedSQL: [String] = []
    
    public init() {}
    
    // MARK: - Test Helpers
    
    /// All SQL that has been executed (for verification in tests)
    public var executionLog: [String] { executedSQL }
    
    /// Seed test data directly
    public func seed(table: String, rows: [[String: Any?]]) {
        tables[table] = rows
    }
    
    /// Clear all data
    public func reset() {
        tables.removeAll()
        executedSQL.removeAll()
    }
    
    // MARK: - DatabaseDriver Protocol
    
    public func query(_ sql: String) -> ResultSet? {
        executedSQL.append(sql)
        
        // Parse table name from simple SELECT
        guard let tableName = parseTableName(from: sql) else {
            return MockResultSet(rows: [])
        }
        
        let rows = tables[tableName] ?? []
        return MockResultSet(rows: rows.map { MockRow($0) })
    }
    
    @discardableResult
    public func execute(_ sql: String) -> Bool {
        executedSQL.append(sql)
        return true
    }
    
    @discardableResult
    public func transaction(_ statements: [String]) -> Bool {
        executedSQL.append(contentsOf: statements)
        return true
    }
    
    public func scalar<T>(_ sql: String) -> T? {
        executedSQL.append(sql)
        
        // Return mock count if it's a COUNT query
        if sql.lowercased().contains("count") {
            if let tableName = parseTableName(from: sql) {
                return Int64(tables[tableName]?.count ?? 0) as? T
            }
        }
        return nil
    }
    
    // MARK: - Private
    
    private func parseTableName(from sql: String) -> String? {
        // Very simple parser - just for testing
        let lowered = sql.lowercased()
        if let range = lowered.range(of: "from ") {
            let afterFrom = sql[range.upperBound...]
            let tableName = afterFrom.split(separator: " ").first
            return tableName.map(String.init)
        }
        return nil
    }
}

