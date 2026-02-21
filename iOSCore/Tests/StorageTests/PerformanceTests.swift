import XCTest
import Combine
@testable import Storage
import StateApp

/// Uses PersonPerf_0 — separate from RepositoryTests (Person_0).
private struct PersonPerf: Storable, Equatable {
    static var version: Int = 0
    let id: UUID
    let name: String
    let age: Int
    init(name: String, age: Int) {
        self.id = UUID()
        self.name = name
        self.age = age
    }
    enum IndexedFields: IndexableKeys { case name, age }
}

/// Uses PersonPerfSparse_0 — separate file for sparse-fetch test to avoid DB contention.
private struct PersonPerfSparse: Storable, Equatable {
    static var version: Int = 0
    let id: UUID
    let name: String
    let age: Int
    init(name: String, age: Int) {
        self.id = UUID()
        self.name = name
        self.age = age
    }
    enum IndexedFields: IndexableKeys { case name, age }
}

class PerformanceTests: XCTestCase {
    var cancellables = Set<AnyCancellable>()

    private func generateDummies(count: Int) -> [PersonPerf] {
        (1...count).map { PersonPerf(name: "Person_\($0)", age: $0) }
    }

    private func makeRepository() -> Repository<PersonPerf> {
        Repository<PersonPerf>(freshStart: true)
    }

    private func waitForItemsLoaded<T: Storable & Equatable>(_ repo: Repository<T>, count: Int, timeout: TimeInterval = 10) {
        let exp = XCTestExpectation(description: "Items loaded")
        repo.stateApp.$state
            .sink { state in
                if state.itemsLoaded && state.totalCount == count {
                    exp.fulfill()
                }
            }
            .store(in: &cancellables)
        wait(for: [exp], timeout: timeout)
    }

    private func measureAverage(iterations: Int = 5, block: () -> Void) -> TimeInterval {
        var times: [TimeInterval] = []
        for _ in 0..<iterations {
            let start = CFAbsoluteTimeGetCurrent()
            block()
            times.append(CFAbsoluteTimeGetCurrent() - start)
        }
        return times.reduce(0, +) / Double(times.count)
    }

    // MARK: - Bulk Add

    /// Bulk add of 100 items should complete in under 500ms.
    func testBulkAddPerformance() {
        let dummies = generateDummies(count: 100)

        let avgMs = measureAverage(iterations: 3) {
            let repo = makeRepository()
            let exp = XCTestExpectation(description: "Add complete")
            repo.stateApp.$state
                .sink { state in
                    if state.dbExists && state.itemsLoaded && state.totalCount == 100 {
                        exp.fulfill()
                    }
                }
                .store(in: &cancellables)
            repo.dispatch(.add(items: dummies))
            wait(for: [exp], timeout: 5)
        } * 1000

        XCTAssertLessThan(avgMs, 500, "Bulk add of 100 items took \(Int(avgMs))ms (threshold: 500ms)")
    }

    // MARK: - Subscript Loop (cache hits after pre-warm)

    /// 100 sequential subscript accesses (cache hits) should complete in under 50ms.
    func testSubscriptLoopPerformance() {
        let repo = makeRepository()
        repo.dispatch(.add(items: generateDummies(count: 150)))
        waitForItemsLoaded(repo, count: 150)

        let avgMs = measureAverage(iterations: 5) {
            for i in 0..<100 {
                _ = repo[i]
            }
        } * 1000

        XCTAssertLessThan(avgMs, 50, "100 subscript accesses took \(Int(avgMs))ms (threshold: 50ms)")
    }

    // MARK: - Subscript with Fetches

    /// 20 subscript accesses across sparse indices — under 150ms.
    /// Uses PersonPerfSparse (separate DB file) to avoid contention with prior tests.
    func testSubscriptWithFetchesPerformance() {
        let repo = Repository<PersonPerfSparse>(freshStart: true)
        let dummies = (1...100).map { PersonPerfSparse(name: "Person_\($0)", age: $0) }
        repo.dispatch(.add(items: dummies))
        waitForItemsLoaded(repo, count: 100)

        let avgMs = measureAverage(iterations: 3) {
            for i in stride(from: 0, to: 100, by: 5) {
                _ = repo[i]
            }
        } * 1000

        XCTAssertLessThan(avgMs, 150, "20 sparse subscript accesses took \(Int(avgMs))ms (threshold: 150ms)")
    }

    override func tearDown() {
        cancellables.removeAll()
    }
}
