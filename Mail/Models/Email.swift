import Foundation
import MailCore

struct EmailAddress: Equatable, Codable {
    let address: String
    let displayName: String
}

// Simplified Email Struct
struct Email: Storable, Equatable, Codable {
    let id: UUID               // Storable-compatible UUID (required by the `Storable` protocol)
    let imapUID: UInt32        // MailCore2-specific UID for IMAP operations
    let subject: String
    var body: String
    let sender: EmailAddress
    let recipients: [EmailAddress]
    let date: Date
    let flags: Int
    let hasAttachments: Bool

    static var version: Int { 1 }

    enum IndexedFields: IndexableKeys {
        case messageId, subject, sender, date
    }

    init(message: MCOIMAPMessage) {
        self.id = UUID()
        self.imapUID = message.uid
        self.subject = message.header.subject ?? ""

        self.sender = EmailAddress(
            address: message.header.from?.mailbox ?? "",
            displayName: message.header.from?.displayName ?? ""
        )
        self.recipients = message.header.to?.compactMap {
            EmailAddress(
                address: ($0 as? MCOAddress)?.mailbox ?? "",
                displayName: ($0 as? MCOAddress)?.displayName ?? ""
            )
        } ?? []

        self.date = message.header.date ?? Date()
        self.flags = message.flags.rawValue
        self.hasAttachments = !(message.attachments()?.isEmpty ?? true)
        self.body = "" // Body is fetched separately
    }
}
