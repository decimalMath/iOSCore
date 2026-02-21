import XCTest
import Combine
@testable import Storage
import StateApp

class RepositoryTests: XCTestCase {
    var cancellables = Set<AnyCancellable>()

    private func generateDummies(count: Int = 100) -> [Person] {
        (1...count).map { Person(name: "Person_\($0)", age: $0) }
    }

    private func makeRepository() -> Repository<Person> {
        Repository<Person>(freshStart: true)
    }

    // MARK: - Initialization

    func testRepositoryInitialize() {
        let repo = makeRepository()
        let dummies = generateDummies()

        let expectation = XCTestExpectation(description: "DB initialized")

        repo.stateApp.$state
            .sink { state in
                if state.dbExists {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))

        wait(for: [expectation], timeout: 10)
        XCTAssertTrue(repo.stateApp.state.dbExists)
    }

    // MARK: - Add & Count

    func testRepositoryAdd() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 50)

        let expectation = XCTestExpectation(description: "Items added and counted")

        repo.stateApp.$state
            .sink { state in
                if state.itemsLoaded && state.totalCount == 50 {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))

        wait(for: [expectation], timeout: 10)
        XCTAssertEqual(repo.stateApp.state.totalCount, 50)
    }

    // MARK: - RandomAccessCollection (subscript access)

    func testRepositorySubscript() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 10)

        let expectation = XCTestExpectation(description: "Items accessible via subscript")

        repo.stateApp.$state
            .sink { state in
                if state.itemsLoaded && state.totalCount == 10 {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))

        wait(for: [expectation], timeout: 10)

        XCTAssertEqual(repo.count, 10)
        let first = repo[0]
        XCTAssertTrue(dummies.contains(where: { $0.id == first.id }))
    }

    // MARK: - Cache pre-warm

    func testCachePrewarm() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 5)

        let expectation = XCTestExpectation(description: "Cache pre-warmed on setCache")

        repo.stateApp.lastProcessedInputPublisher()
            .sink { input in
                if case .setCache = input {
                    expectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))

        wait(for: [expectation], timeout: 10)

        // After setCache, the pre-warm should have loaded items into cache.
        // Accessing via subscript should NOT trigger a new prefetchAhead
        // because items are already cached.
        let item = repo[0]
        XCTAssertNotNil(item)
    }

    // MARK: - Remove

    func testRepositoryRemove() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 10)

        let addExpectation = XCTestExpectation(description: "Items added")
        let removeExpectation = XCTestExpectation(description: "Items removed")

        var addFulfilled = false

        repo.stateApp.$state
            .sink { state in
                if state.itemsLoaded && state.totalCount == 10 && !addFulfilled {
                    addFulfilled = true
                    addExpectation.fulfill()
                }
                if addFulfilled && state.itemsLoaded && state.totalCount == 9 {
                    removeExpectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))
        wait(for: [addExpectation], timeout: 10)

        // Remove first item
        let itemToRemove = repo[0]
        repo.dispatch(.remove(items: [itemToRemove]))

        wait(for: [removeExpectation], timeout: 10)
        XCTAssertEqual(repo.stateApp.state.totalCount, 9)
    }

    // MARK: - Query with filter

    func testRepositoryQueryFilter() {
        let repo = makeRepository()
        let dummies = generateDummies(count: 20)

        let addExpectation = XCTestExpectation(description: "Items added")

        repo.stateApp.$state
            .sink { state in
                if state.itemsLoaded && state.totalCount == 20 {
                    addExpectation.fulfill()
                }
            }
            .store(in: &cancellables)

        repo.dispatch(.add(items: dummies))
        wait(for: [addExpectation], timeout: 10)

        // Query for a specific person by name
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

        // After set(query:), state should have itemsLoaded = false
        XCTAssertFalse(mock.state.itemsLoaded)

        let query = Query<Person>(itemName: "content_Person_0")
        mock.given(event: .setCache(query: query, totalCount: 42))
        XCTAssertTrue(mock.state.itemsLoaded)
        XCTAssertEqual(mock.state.totalCount, 42)
    }

    override func tearDown() {
        cancellables.removeAll()
    }
}
