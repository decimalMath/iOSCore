import Foundation
import MailCore
import Combine

protocol EmailServiceProtocol {
    func connect() -> AnyPublisher<Void, Error>
    func fetchEmails(folder: String, limit: Int) -> AnyPublisher<[Email], Error>
    func fetchEmailBody(messageId: UInt32) -> AnyPublisher<String, Error>
    func downloadAttachment(uid: UInt32, part: MCOIMAPPart) -> AnyPublisher<URL, Error>
}

class EmailService: EmailServiceProtocol {    
    private let session: MCOIMAPSession

    init(host: String, port: UInt32, username: String, password: String) {
        self.session = MCOIMAPSession()
        self.session.hostname = host
        self.session.port = port
        self.session.username = username
        self.session.password = password
        self.session.connectionType = .TLS
    }

    func connect() -> AnyPublisher<Void, Error> {
        Future { [weak self] promise in
            guard let self = self else { return }
            let operation = self.session.checkAccountOperation()
            operation?.start { error in
                if let error = error {
                    promise(.failure(error))
                } else {
                    promise(.success(()))
                }
            }
        }.eraseToAnyPublisher()
    }

    func fetchEmails(folder: String = "INBOX", limit: Int = 100) -> AnyPublisher<[Email], Error> {
        Future { [weak self] promise in
            guard let self = self else { return }

            // Retrieve last synced UID from persistent storage
            let lastSyncedUID = UserDefaults.standard.value(forKey: "lastSyncedUID") as? UInt32

            if let lastUID = lastSyncedUID {
                // Fetch emails after the last synced UID
                let range = MCORange(location: UInt64(lastUID + 1), length: UINT64_MAX)
                let fetchOperation = self.session.fetchMessagesOperation(
                    withFolder: folder,
                    requestKind: [.headers, .flags],
                    uids: MCOIndexSet(range: range)
                )

                fetchOperation?.start { error, messages, _ in
                    if let error = error {
                        promise(.failure(error))
                        return
                    }

                    // Convert fetched messages to Email models
                    let emails = (messages)?.map { Email(message: $0) } ?? []
                    if let maxUID = emails.map(\.imapUID).max() {
                        // Update last synced UID
                        UserDefaults.standard.set(maxUID, forKey: "lastSyncedUID")
                    }
                    promise(.success(emails))
                }
            } else {
                // First run: Fetch the last 100 emails
                let operation = self.session.fetchMessagesByNumberOperation(
                    withFolder: folder,
                    requestKind: [.headers, .flags],
                    numbers: MCOIndexSet(range: MCORange(location: 1, length: UInt64(limit)))
                )

                operation?.start { error, messages, _ in
                    if let error = error {
                        promise(.failure(error))
                        return
                    }

                    let emails = (messages)?.map { Email(message: $0) } ?? []

                    if let maxUID = emails.map(\.imapUID).max() {
                        // Store the UID of the most recent email
                        UserDefaults.standard.set(maxUID, forKey: "lastSyncedUID")
                    }

                    promise(.success(emails))
                }
            }
        }.eraseToAnyPublisher()
    }

    func fetchEmailBody(messageId: UInt32) -> AnyPublisher<String, Error> {
        Future { [weak self] promise in
            guard let self = self else { return }

            // Fetch the raw email data
            let operation = self.session.fetchMessageOperation(withFolder: "INBOX", uid: messageId)
            operation?.start { error, data in
                if let error = error {
                    promise(.failure(error))
                    return
                }

                guard let data = data else {
                    promise(.failure(NSError(domain: "EmailService", code: -1, userInfo: [NSLocalizedDescriptionKey: "No message data found"])))
                    return
                }

                // Parse the raw email data
                if let parser = MCOMessageParser(data: data) {
                    let htmlBody = parser.htmlBodyRendering() ?? ""
                    let plainTextBody = parser.plainTextBodyRendering() ?? ""

                    // Prefer HTML body if available
                    promise(.success(!htmlBody.isEmpty ? htmlBody : plainTextBody))
                } else {
                    promise(.failure(NSError(domain: "EmailService", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to parse message data"])))
                }
            }
        }.eraseToAnyPublisher()
    }

    func downloadAttachment(uid: UInt32, part: MCOIMAPPart) -> AnyPublisher<URL, Error> {
        Future { [weak self] promise in
            guard let self = self else { return }

            // Create the fetch operation for the attachment
            let fetchAttachmentOperation = self.session.fetchMessageAttachmentOperation(
                withFolder: "INBOX",
                uid: uid, // Use the UID of the parent message
                partID: part.partID,
                encoding: part.encoding
            )

            fetchAttachmentOperation?.start { error, data in
                if let error = error {
                    promise(.failure(error))
                    return
                }

                guard let attachmentData = data else {
                    promise(.failure(NSError(domain: "AttachmentError", code: 0, userInfo: [NSLocalizedDescriptionKey: "No data received"])))
                    return
                }

                // Generate a local file URL to save the attachment
                let fileManager = FileManager.default
                let documentDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
                let fileName = part.filename ?? "attachment-\(UUID().uuidString)"
                let fileURL = documentDirectory.appendingPathComponent(fileName)

                do {
                    // Write the data to disk
                    try attachmentData.write(to: fileURL, options: .atomic)
                    print("Attachment saved to: \(fileURL)")
                    promise(.success(fileURL))
                } catch {
                    promise(.failure(error))
                }
            }
        }.eraseToAnyPublisher()
    }
}
