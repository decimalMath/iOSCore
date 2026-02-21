import XCTest
@testable import Storage

class SQLAndModelStoreTests: XCTestCase {
    var sqlStore: SQLStore<Person>!
    var modelBuilder: ModelBuilder<Person>!

    override func setUp() {
        let tempPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_\(UUID().uuidString)")
        sqlStore = SQLStore<Person>(fullPath: tempPath, freshStart: true)
        modelBuilder = ModelBuilder<Person>()
    }

    // MARK: - Table creation via reflection

    func testTableCreation() {
        let person = Person(name: "Test", age: 1)

        XCTAssertFalse(sqlStore.execute(modelBuilder.existsSQL()))

        XCTAssertTrue(sqlStore.execute(modelBuilder.createSQL(for: person)))
        XCTAssertTrue(sqlStore.execute(modelBuilder.existsSQL()))
    }

    // MARK: - Insert and query

    func testInsertAndQuery() {
        let person = Person(name: "Alice", age: 30)
        sqlStore.execute(modelBuilder.createSQL(for: person))
        sqlStore.execute(modelBuilder.createFTSSQL(for: person))

        sqlStore.transaction(sqlStatements: modelBuilder.addItem(person))

        let query = modelBuilder.defaultQuery()
        guard let results = sqlStore.query(query.sql()),
              let items = try? modelBuilder.createObjects(results: results) else {
            XCTFail("Failed to query items")
            return
        }

        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.name, "Alice")
        XCTAssertEqual(items.first?.age, 30)
        XCTAssertEqual(items.first?.id, person.id)
    }

    // MARK: - Count via scalar

    func testScalarCount() {
        let person = Person(name: "Bob", age: 25)
        sqlStore.execute(modelBuilder.createSQL(for: person))
        sqlStore.execute(modelBuilder.createFTSSQL(for: person))

        let emptyCount: Int64? = sqlStore.scalar(using: modelBuilder.defaultQuery().sqlCount)
        XCTAssertEqual(emptyCount, 0)

        sqlStore.transaction(sqlStatements: modelBuilder.addItem(person))
        let count: Int64? = sqlStore.scalar(using: modelBuilder.defaultQuery().sqlCount)
        XCTAssertEqual(count, 1)
    }

    // MARK: - Delete

    func testDelete() {
        let person = Person(name: "Charlie", age: 40)
        sqlStore.execute(modelBuilder.createSQL(for: person))
        sqlStore.execute(modelBuilder.createFTSSQL(for: person))

        sqlStore.transaction(sqlStatements: modelBuilder.addItem(person))

        let countBefore: Int64? = sqlStore.scalar(using: modelBuilder.defaultQuery().sqlCount)
        XCTAssertEqual(countBefore, 1)

        sqlStore.transaction(sqlStatements: modelBuilder.delete(item: person))

        let countAfter: Int64? = sqlStore.scalar(using: modelBuilder.defaultQuery().sqlCount)
        XCTAssertEqual(countAfter, 0)
    }

    // MARK: - Transaction with multiple items

    func testBulkInsert() {
        let people = (1...50).map { Person(name: "Person_\($0)", age: $0) }
        let first = people.first!

        sqlStore.execute(modelBuilder.createSQL(for: first))

        let contentSQL = people.flatMap { modelBuilder.addItem($0) }
            .filter { !$0.contains("search_") }
        sqlStore.transaction(sqlStatements: contentSQL)

        let count: Int64? = sqlStore.scalar(using: modelBuilder.defaultQuery().sqlCount)
        XCTAssertEqual(count, 50)
    }

    // MARK: - Query with filter

    func testQueryWithFilter() {
        let people = (1...10).map { Person(name: "Person_\($0)", age: $0 * 10) }
        let first = people.first!

        sqlStore.execute(modelBuilder.createSQL(for: first))
        sqlStore.execute(modelBuilder.createFTSSQL(for: first))

        let allSQL = people.flatMap { modelBuilder.addItem($0) }
        sqlStore.transaction(sqlStatements: allSQL)

        let query = modelBuilder.defaultQuery()
            .addFilter(expression: "age > 50")
        guard let results = sqlStore.query(query.sql()),
              let items = try? modelBuilder.createObjects(results: results) else {
            XCTFail("Query failed")
            return
        }

        XCTAssertEqual(items.count, 5)
        XCTAssertTrue(items.allSatisfy { $0.age > 50 })
    }

    // MARK: - Index creation

    func testIndexCreation() {
        let person = Person(name: "Test", age: 1)
        sqlStore.execute(modelBuilder.createSQL(for: person))

        let indexSQLs = modelBuilder.createIndexesSQL()
        XCTAssertFalse(indexSQLs.isEmpty)

        for sql in indexSQLs {
            XCTAssertTrue(sqlStore.execute(sql))
        }
    }
}
