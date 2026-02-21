import XCTest
@testable import Storage

class QueryAndPageTests: XCTestCase {

    // MARK: - Page

    func testPageDefaults() {
        let page = Page()
        XCTAssertEqual(page.start, 0)
        XCTAssertEqual(page.count, Constants.pageSize)
    }

    func testPageSQL() {
        let page = Page(start: 10, count: 50)
        XCTAssertEqual(page.sql, "LIMIT 10, 50")
    }

    func testPageNext() {
        let page = Page(start: 0, count: 25)
        let next = page.next
        XCTAssertEqual(next.start, 25)
        XCTAssertEqual(next.count, 25)
    }

    func testPageContains() {
        let page = Page(start: 100, count: 50)
        XCTAssertTrue(page.contains(index: 100))
        XCTAssertTrue(page.contains(index: 125))
        XCTAssertTrue(page.contains(index: 150))
        XCTAssertFalse(page.contains(index: 99))
        XCTAssertFalse(page.contains(index: 151))
    }

    func testPageAround() {
        let page = Page.around(200)
        XCTAssertEqual(page.start, 200 - Constants.pageSize)
        XCTAssertEqual(page.count, Constants.pageSize)

        let pageNearZero = Page.around(10)
        XCTAssertEqual(pageNearZero.start, 0)
    }

    // MARK: - Query SQL generation

    func testBasicQuerySQL() {
        let query = ModelBuilder<Person>().defaultQuery()
        let sql = query.sql()
        XCTAssertTrue(sql.hasPrefix("SELECT id, fullObjectData from content_Person_0"))
        XCTAssertTrue(sql.contains("LIMIT"))
    }

    func testQueryWithFilter() {
        let query = ModelBuilder<Person>().defaultQuery()
            .addFilter(expression: "name == \"Alice\"")
        let sql = query.sql()
        XCTAssertTrue(sql.contains("WHERE name == \"Alice\""))
    }

    func testQueryWithSort() {
        let query = ModelBuilder<Person>().defaultQuery()
            .addSort(field: .age, expression: "DESC")
        let sql = query.sql()
        XCTAssertTrue(sql.contains("ORDER BY age DESC"))
    }

    func testQueryWithFilterAndSort() {
        let query = ModelBuilder<Person>().defaultQuery()
            .addFilter(field: .name, expression: "== \"Bob\"")
            .addSort(field: .age, expression: "ASC")
        let sql = query.sql()
        XCTAssertTrue(sql.contains("WHERE name == \"Bob\""))
        XCTAssertTrue(sql.contains("ORDER BY age ASC"))
    }

    func testQueryCount() {
        let query = ModelBuilder<Person>().defaultQuery()
            .addFilter(expression: "age > 18")
        XCTAssertTrue(query.sqlCount.contains("SELECT count(id)"))
        XCTAssertTrue(query.sqlCount.contains("WHERE age > 18"))
    }

    func testQueryPagination() {
        let query = ModelBuilder<Person>().defaultQuery()
            .set(page: Page(start: 20, count: 10))
        let sql = query.sql()
        XCTAssertTrue(sql.contains("LIMIT 20, 10"))
    }

    // MARK: - Cursor pagination

    func testCursorQuery() {
        let query = ModelBuilder<Person>().defaultQuery()
            .setCursor(field: .age, value: "25", direction: .descending)
        let sql = query.sql()
        XCTAssertTrue(sql.contains("age <= '25'"))
        XCTAssertTrue(sql.contains("ORDER BY age DESC"))
        XCTAssertFalse(sql.contains("LIMIT 0,"))
    }

    func testCursorQueryWithTiebreaker() {
        let testId = UUID().uuidString
        let query = ModelBuilder<Person>().defaultQuery()
            .setCursor(field: .age, value: "25", tiebreakerId: testId, direction: .descending)
        let sql = query.sql()
        XCTAssertTrue(sql.contains("age < '25'"))
        XCTAssertTrue(sql.contains("id < '\(testId)'"))
    }

    func testCursorQueryWithLimit() {
        let query = ModelBuilder<Person>().defaultQuery()
            .setCursor(field: .age, value: "25", limit: 10, direction: .ascending)
        let sql = query.sql()
        XCTAssertTrue(sql.contains("age >= '25'"))
        XCTAssertTrue(sql.contains("LIMIT 10"))
    }
}
