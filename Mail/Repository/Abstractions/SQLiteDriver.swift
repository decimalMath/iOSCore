//
//  SQLiteDriver.swift
//  Mail
//
//  SQLite-specific implementation of DatabaseDriver
//

import Foundation
import SQLite

// MARK: - SQLite Row Implementation

/// Wraps SQLite's Statement row as our Row protocol
public struct SQLiteRow: Row {
    private let values: [Any?]
    public let columnNames: [String]
    
    init(values: [Any?], columnNames: [String]) {
        self.values = values
        self.columnNames = columnNames
    }
    
    public subscript(column: String) -> Any? {
        guard let index = columnNames.firstIndex(of: column) else { return nil }
        return values[index]
    }
    
    public subscript(index: Int) -> Any? {
        guard index >= 0 && index < values.count else { return nil }
        return values[index]
    }
}

// MARK: - SQLite Result Set Implementation

/// Wraps SQLite's Statement as our ResultSet protocol
public class SQLiteResultSet: ResultSet {
    public typealias Element = Row
    
    private let statement: Statement
    public let columnNames: [String]
    
    init(statement: Statement) {
        self.statement = statement
        self.columnNames = statement.columnNames
    }
    
    public func makeIterator() -> SQLiteResultSetIterator {
        SQLiteResultSetIterator(statement: statement, columnNames: columnNames)
    }
}

public struct SQLiteResultSetIterator: IteratorProtocol {
    public typealias Element = Row
    
    private var statement: Statement
    private let columnNames: [String]
    private var iterator: Statement.Iterator
    
    init(statement: Statement, columnNames: [String]) {
        self.statement = statement
        self.columnNames = columnNames
        self.iterator = statement.makeIterator()
    }
    
    public mutating func next() -> Row? {
        guard let row = iterator.next() else { return nil }
        // Extract values, preserving Blob/Data types properly
        let values: [Any?] = (0..<columnNames.count).map { index -> Any? in
            guard let binding = row[index] else { return nil }
            // The binding is already the correct type (Int64, Double, String, Blob, etc.)
            return binding
        }
        return SQLiteRow(values: values, columnNames: columnNames)
    }
}

// MARK: - SQLite Driver Implementation

/// SQLite implementation of DatabaseDriver
public class SQLiteDriver: DatabaseDriver {
    private let connection: Connection
    
    public init?(path: URL, freshStart: Bool = false) {
        do {
            if freshStart {
                try? FileManager.default.removeItem(at: path)
            }
            self.connection = try Connection(path.absoluteString)
            try connection.run("PRAGMA journal_mode=WAL;")
        } catch {
            print("SQLiteDriver init error: \(error.localizedDescription)")
            return nil
        }
    }
    
    public func query(_ sql: String) -> ResultSet? {
        do {
            let statement = try connection.prepare(sql)
            return SQLiteResultSet(statement: statement)
        } catch let Result.error(message, _, _) {
            print("SQLite query error: \(message)")
            return nil
        } catch {
            print("Query error: \(error.localizedDescription)")
            return nil
        }
    }
    
    @discardableResult
    public func execute(_ sql: String) -> Bool {
        do {
            try connection.run(sql)
            return true
        } catch let Result.error(message, _, _) {
            if message.contains("no such table") {
                print("⏳ Table not yet created (schema builds on first insert): \(message)")
            } else {
                print("SQLite execute error: \(message) — SQL: \(sql.prefix(120))")
            }
            return false
        } catch {
            print("Execute error: \(error.localizedDescription) — SQL: \(sql.prefix(120))")
            return false
        }
    }
    
    @discardableResult
    public func transaction(_ statements: [String]) -> Bool {
        do {
            try connection.transaction {
                for sql in statements {
                    try connection.run(sql)
                }
            }
            return true
        } catch let Result.error(message, _, _) {
            print("SQLite transaction error: \(message)")
            return false
        } catch {
            print("Transaction error: \(error.localizedDescription)")
            return false
        }
    }
    
    public func scalar<T>(_ sql: String) -> T? {
        do {
            let value = try connection.scalar(sql)
            return value as? T
        } catch {
            if error.localizedDescription.contains("no such table") {
                print("⏳ Table not yet created (schema builds on first insert), skipping count")
            } else {
                print("SQLite scalar error: \(error.localizedDescription) — SQL: \(sql.prefix(120))")
            }
            return nil
        }
    }
}

