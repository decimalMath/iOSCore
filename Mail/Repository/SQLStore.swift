//
//  SQLManager.swift
//  Core
//
//  Created by 1Hyper Space on 4/17/21.
//

import Foundation

/// SQLStore now wraps DatabaseDriver instead of using SQLite directly
/// This maintains backward compatibility while using the abstraction layer
class SQLStore<S: Storable> {

    private let driver: DatabaseDriver

    public init?(fullPath: URL? = nil,
                 freshStart: Bool = false) {

        let fullPath = fullPath ?? FileManager.getDocumentsDirectory().appendingPathComponent(S.versionedName)

        guard let sqliteDriver = SQLiteDriver(path: fullPath, freshStart: freshStart) else {
            print("Error: Could not create SQLite driver")
            return nil
        }
        
        self.driver = sqliteDriver
    }
    
    /// Initialize with any DatabaseDriver (for testing)
    public init(driver: DatabaseDriver) {
        self.driver = driver
    }

    public func scalar<V>(using query: String) -> V? {
        driver.scalar(query)
    }

    @discardableResult
    public func transaction(sqlStatements: [String]) -> Bool {
        driver.transaction(sqlStatements)
    }

    public func query(_ sql: String) -> ResultSet? {
        print("QUERY: \(sql)")
        return driver.query(sql)
    }

    @discardableResult
    public func execute(_ queryString: String) -> Bool {
        driver.execute(queryString)
    }
}

// MARK: - Backward Compatibility

extension SQLStore {
    /// Deprecated: Use query() instead - returns ResultSet
    /// Kept for migration period
    @available(*, deprecated, message: "Use query() which returns ResultSet instead")
    public func prepare(_ sql: String) -> ResultSet? {
        query(sql)
    }
}
