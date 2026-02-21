import Foundation
import Storage

struct MessageThread: Storable, Equatable {
    var id: UUID
    var name: String
    var lastMessage: String
    var timestamp: Date
    var unreadCount: Int
    var tags: String? = nil

    static var version: Int { 1 }

    enum IndexedFields: IndexableKeys {
        case name, lastMessage, timestamp, unreadCount
    }
}

enum SentimentType: Equatable & Codable & CaseIterable {
    case affectionate
    case supportive
    case playful
    case neutral
    case stressed
    case frustrated
    case concerned
    case conflicted
    case manipulative
    case threatening
    case fake
}
