import XCTest
@testable import Storage
import StateApp

class RepositoryTests: XCTestCase {

    private func generateDummies(count: Int = 100) -> [Person] {
        (1...count).map { Person(name: "Person_\($0)", age: $0) }
    }

    private func makeRepository() -> Repository<Person> {
        Repository<Person>(freshStart: true)
    }

    private func waitForState<T: Storable & Equatable>(
        _ repo: Repository<T>,
        timeout: TimeInterval = 10,
        condition: @escaping (RepositoryApp<T>.State) -> Bool
    ) {
        let exp = XCTestExpectation(description: "State condition met")
        let task = Task {
            for await _ in repo.stateApp.events() {
                if condition(repo.stateApp.state) {
                    exp.fulfill()
                    break
                }
            }
        }
        if condition(repo.stateApp.state) { exp.fulfill() }
        wait(for: [exp], timeout: timeout)
        task.cancel()
    }

    // MARK: - Initialization

    func testRepositoryInitialize() {
        let repo = makeRepository()
        let dummies = generateDummies()

        repo.dispatch(.add(items: dummies))

        waitForState(repo) { $0.dbExists }
        XCTAssertTrue(repo.stateApp.state.dbExists)
    }

    // MARK: - Add & Count

    func testRepositoryAdd() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 50)

        repo.dispatch(.add(items: dummies))

        waitForState(repo) { $0.itemsLoaded && $0.totalCount == 50 }
        XCTAssertEqual(repo.stateApp.state.totalCount, 50)
    }

    // MARK: - RandomAccessCollection (subscript access)

    func testRepositorySubscript() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 10)

        repo.dispatch(.add(items: dummies))

        waitForState(repo) { $0.itemsLoaded && $0.totalCount == 10 }

        XCTAssertEqual(repo.count, 10)
        let first = repo[0]
        XCTAssertTrue(dummies.contains(where: { $0.id == first.id }))
    }

    // MARK: - Cache pre-warm

    func testCachePrewarm() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 5)

        let expectation = XCTestExpectation(description: "Cache pre-warmed on setCache")
        let task = Task {
            for await event in repo.stateApp.events() {
                if case .setCache = event {
                    expectation.fulfill()
                    break
                }
            }
        }

        repo.dispatch(.add(items: dummies))

        wait(for: [expectation], timeout: 10)
        task.cancel()

        let item = repo[0]
        XCTAssertNotNil(item)
    }

    // MARK: - Remove

    func testRepositoryRemove() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 10)

        repo.dispatch(.add(items: dummies))
        waitForState(repo) { $0.itemsLoaded && $0.totalCount == 10 }

        let itemToRemove = repo[0]
        repo.dispatch(.remove(items: [itemToRemove]))

        waitForState(repo) { $0.itemsLoaded && $0.totalCount == 9 }
        XCTAssertEqual(repo.stateApp.state.totalCount, 9)
    }

    // MARK: - Query with filter

    func testRepositoryQueryFilter() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 20)

        repo.dispatch(.add(items: dummies))
        waitForState(repo) { $0.itemsLoaded && $0.totalCount == 20 }

        let filtered = repo.getAll(
            with: repo.modelBuilder.defaultQuery()
                .addFilter(expression: "name == \"Person_5\"")
        )
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.name, "Person_5")
    }

    // MARK: - State machine flow

    func testStateMachineFlow() {
        let mock = MockApp<RepositoryApp<Person>>()

        mock.given(event: .set(query: Query(itemName: "content_Person_0")))
            .assert(effects: .reloadCache)

        XCTAssertFalse(mock.state.itemsLoaded)

        let query = Query<Person>(itemName: "content_Person_0")
        mock.given(event: .setCache(query: query, totalCount: 42))
        XCTAssertTrue(mock.state.itemsLoaded)
        XCTAssertEqual(mock.state.totalCount, 42)
    }
}
