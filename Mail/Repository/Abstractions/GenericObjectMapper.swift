//
//  GenericObjectMapper.swift
//  Mail
//
//  Library-agnostic object mapper - converts rows to domain objects
//

import Foundation

/// Generic object mapper that works with any database driver
/// No SQLite imports needed - just uses the Row protocol
public class GenericObjectMapper<S: Storable>: ObjectMapper {
    public typealias Model = S
    
    private let decoder = JSONDecoder()
    
    public init() {}
    
    public func map(results: ResultSet) throws -> [S] {
        try results.compactMap { row in
            try map(row: row)
        }
    }
    
    public func map(row: Row) throws -> S {
        // The full object is stored as JSON in fullObjectData column
        guard let data = row["fullObjectData"] as? Data else {
            throw MappingError.missingData(column: "fullObjectData")
        }
        
        return try decoder.decode(S.self, from: data)
    }
}

// MARK: - Mapping Errors

public enum MappingError: Error, LocalizedError {
    case missingData(column: String)
    case decodingFailed(underlying: Error)
    
    public var errorDescription: String? {
        switch self {
        case .missingData(let column):
            return "Missing data in column: \(column)"
        case .decodingFailed(let error):
            return "Failed to decode object: \(error.localizedDescription)"
        }
    }
}

