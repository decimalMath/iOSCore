import Foundation
import Storage

// Role can be in a thread or in a message
enum Role: String, Codable {
    case user
    case me
    case ai
}

struct Message: Storable, Equatable {
    var id: UUID
    var role: Role = .user
    let user: String?  // nil for assistant/system messages
    var content: String
    let timestamp: Date
    let conversationId: UUID
    var tags: String? = nil
    var type: MessageType? = nil

    static var version: Int { 1 }

    enum IndexedFields: IndexableKeys {
        case content, user, timestamp, conversationId, role
    }
}

// MARK: - Message Type Extension
public enum MessageType: String, Codable {
    case text
    case image
    case audio
    case video
    case document
    case unknown
}

