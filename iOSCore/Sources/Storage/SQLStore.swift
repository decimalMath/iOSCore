import Foundation

/// SQLStore now wraps DatabaseDriver instead of using SQLite directly
/// This maintains backward compatibility while using the abstraction layer
class SQLStore<S: Storable> {

    private let driver: DatabaseDriver

    init?(fullPath: URL? = nil,
          freshStart: Bool = false) {

        let fullPath = fullPath ?? FileManager.getDocumentsDirectory().appendingPathComponent(S.versionedName)

        guard let sqliteDriver = SQLiteDriver(path: fullPath, freshStart: freshStart) else {
            print("Error: Could not create SQLite driver")
            return nil
        }
        
        self.driver = sqliteDriver
    }
    
    init(driver: DatabaseDriver) {
        self.driver = driver
    }

    func scalar<V>(using query: String) -> V? {
        driver.scalar(query)
    }

    @discardableResult
    func transaction(sqlStatements: [String]) -> Bool {
        driver.transaction(sqlStatements)
    }

    func query(_ sql: String) -> ResultSet? {
        print("QUERY: \(sql)")
        return driver.query(sql)
    }

    @discardableResult
    func execute(_ queryString: String) -> Bool {
        driver.execute(queryString)
    }
}
