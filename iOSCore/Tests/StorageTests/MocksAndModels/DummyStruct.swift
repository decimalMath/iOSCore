import Foundation
@testable import Storage

struct Person: Storable, Equatable {
    static var version: Int = 0

    let id: UUID
    let name: String
    let age: Int

    init(name: String, age: Int) {
        self.id = UUID()
        self.name = name
        self.age = age
    }

    enum IndexedFields: IndexableKeys {
        case name, age
    }
}
