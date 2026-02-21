//
//  SQLiteSchemaBuilder.swift
//  Mail
//
//  SQLite-specific schema generation - keeps all the DSL code isolated
//

import Foundation
import SQLite

/// SQLite implementation of SchemaBuilder
/// This is where ALL SQLite.swift DSL code lives - isolated from the rest of the system
public class SQLiteSchemaBuilder<S: Storable>: SchemaBuilder {
    public typealias Model = S
    
    private let tableName: String
    private let searchTableName: String
    
    // SQLite.swift specific types
    private let contentTable: Table
    private let searchTable: VirtualTable
    
    // Column expressions
    private let id = SQLite.Expression<UUID>("id")
    private let expiresAt = SQLite.Expression<Date?>("expiresAt")
    private let createdAt = SQLite.Expression<Date?>("createdAt")
    private let fullObjectData = SQLite.Expression<Data>("fullObjectData")
    
    public init() {
        self.tableName = "content_\(S.versionedName)"
        self.searchTableName = "search_\(S.versionedName)"
        self.contentTable = Table(tableName)
        self.searchTable = VirtualTable(searchTableName)
    }
    
    public func existsSQL() -> String {
        contentTable.exists.asSQL()
    }
    
    public func createTableSQL(reflecting sample: S) -> String {
        contentTable.create { builder in
            builder.column(id, primaryKey: true)
            builder.column(expiresAt)
            builder.column(createdAt, defaultValue: .now)
            builder.column(fullObjectData)
            
            self.addIndexedColumns(to: builder, reflecting: sample)
        }
    }
    
    /// SQL to create indexes on all IndexedFields (for cursor pagination performance)
    public func createIndexesSQL() -> [String] {
        S.IndexedFields.allCases.map { field in
            // Composite index: field + id (for cursor pagination tiebreaker)
            "CREATE INDEX IF NOT EXISTS idx_\(S.versionedName)_\(field.stringValue) ON \(tableName)(\(field.stringValue), id)"
        }
    }
    
    public func createSearchTableSQL(reflecting sample: S) -> String {
        let config = FTS5Config()
            .column(id, [.unindexed])
            .column(expiresAt, [.unindexed])
            .column(createdAt, [.unindexed])
            .column(fullObjectData, [.unindexed])
        
        let mirror = Mirror(reflecting: sample)
        S.IndexedFields.allCases.forEach { key in
            guard let item = mirror.children.first(where: { $0.label == key.stringValue }),
                  let itemLabel = item.label else { return }
            config.column(itemLabel)
        }
        
        let createTable = searchTable.create(.FTS5(config))
        let createIndex = "CREATE UNIQUE INDEX idx_\(S.versionedName)_unique_id ON \(searchTableName)(id);"
        return createTable + ";" + createIndex
    }
    
    public func insertSQL(for item: S) -> String {
        let setters = buildSetters(for: item)
        return contentTable.insert(or: .replace, setters).asSQL()
    }
    
    public func insertSearchSQL(for item: S) -> String {
        let setters = buildSetters(for: item)
        return searchTable.insert(or: .replace, setters).asSQL()
    }
    
    public func deleteSQL(for item: S) -> String {
        contentTable.filter(id == item.id).delete().asSQL()
    }
    
    public func deleteSearchSQL(for item: S) -> String {
        searchTable.filter(id == item.id).delete().asSQL()
    }
    
    // MARK: - Private Helpers
    
    private func addIndexedColumns(to builder: TableBuilder, reflecting item: S) {
        let mirror = Mirror(reflecting: item)
        
        S.IndexedFields.allCases.forEach { key in
            guard let child = mirror.children.first(where: { $0.label == key.stringValue }),
                  let label = child.label else {
                fatalError("Couldn't find indexed field: \(key.stringValue)")
            }
            
            switch type(of: child.value) {
            case is Int.Type, is Int?.Type:
                builder.column(SQLite.Expression<Int?>(label))
            case is Double.Type, is Double?.Type:
                builder.column(SQLite.Expression<Double?>(label))
            case is String.Type, is String?.Type:
                builder.column(SQLite.Expression<String?>(label))
            case is Date.Type, is Date?.Type:
                builder.column(SQLite.Expression<Date?>(label))
            case is UUID.Type, is UUID?.Type:
                builder.column(SQLite.Expression<UUID?>(label))
            default:
                // Handle RawRepresentable enums (String or Int backed)
                if let stringRawEnum = child.value as? any RawRepresentable,
                   type(of: stringRawEnum.rawValue) == String.self {
                    builder.column(SQLite.Expression<String?>(label))
                } else if let intRawEnum = child.value as? any RawRepresentable,
                          type(of: intRawEnum.rawValue) == Int.self {
                    builder.column(SQLite.Expression<Int?>(label))
                }
                // If not a known type, skip (won't be indexed)
            }
        }
    }
    
    private func buildSetters(for item: S) -> [Setter] {
        var setters: [Setter] = [id <- item.id]
        
        if let expirable = item as? Expirable {
            setters.append(expiresAt <- expirable.expiresAt)
        }
        
        let mirror = Mirror(reflecting: item)
        S.IndexedFields.allCases.forEach { key in
            guard let child = mirror.children.first(where: { $0.label == key.stringValue }),
                  let label = child.label else { return }
            
            switch child.value {
            case let v as Int:    setters.append(Expression<Int?>(label) <- v)
            case let v as String: setters.append(Expression<String?>(label) <- v)
            case let v as Date:   setters.append(Expression<Date?>(label) <- v)
            case let v as Double: setters.append(Expression<Double?>(label) <- v)
            case let v as UUID:   setters.append(Expression<UUID?>(label) <- v)
            default:
                // Handle RawRepresentable enums (String or Int backed)
                if let stringRawEnum = child.value as? any RawRepresentable<String> {
                    setters.append(Expression<String?>(label) <- stringRawEnum.rawValue)
                } else if let intRawEnum = child.value as? any RawRepresentable<Int> {
                    setters.append(Expression<Int?>(label) <- intRawEnum.rawValue)
                }
            }
        }
        
        if let data = try? JSONEncoder().encode(item) {
            setters.append(Expression<Data>("fullObjectData") <- data)
        }
        
        return setters
    }
}

