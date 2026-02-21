//
//  GenericObjectMapper.swift
//  Mail
//
//  Library-agnostic object mapper - converts rows to domain objects
//

import Foundation
import SQLite  // Need this for Blob type

/// Generic object mapper that works with any database driver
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
        // SQLite.swift returns Blob for Data columns
        let data: Data
        
        if let blobData = row["fullObjectData"] as? Blob {
            data = Data(blobData.bytes)
        } else if let directData = row["fullObjectData"] as? Data {
            data = directData
        } else {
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

