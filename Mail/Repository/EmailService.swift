import Foundation
import MailCore
import Combine

protocol EmailServiceProtocol {
    func connect() -> AnyPublisher<Void, Error>
    func fetchEmails(folder: String, limit: Int) -> AnyPublisher<[Email], Error>
    func fetchEmailBody(email: Email) -> AnyPublisher<String, Error>
    func fetchAttachments(for email: Email) -> AnyPublisher<[Attachment], Error>
    func downloadAttachment(_ attachment: Attachment) -> AnyPublisher<Data, Error>
}

class EmailService: EmailServiceProtocol {
    private let session: MCOIMAPSession
    private let emailRepository: Repository<Email>
    private let attachmentRepository: Repository<Attachment>
    
    init(host: String, port: UInt32, username: String, password: String, 
         emailRepository: Repository<Email>,
         attachmentRepository: Repository<Attachment>) {
        self.session = MCOIMAPSession()
        self.session.hostname = host
        self.session.port = port
        self.session.username = username
        self.session.password = password
        self.session.connectionType = .tls
        self.emailRepository = emailRepository
        self.attachmentRepository = attachmentRepository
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
    
    func fetchEmails(folder: String = "INBOX", limit: Int = 50) -> AnyPublisher<[Email], Error> {
        Future { [weak self] promise in
            guard let self = self else { return }
            let requestKind: MCOIMAPMessagesRequestKind = [.headers, .flags, .structure]
            let operation = self.session.fetchMessagesOperation(withFolder: folder, requestKind: requestKind)
            
            operation?.start { error, messages, _ in
                if let error = error {
                    promise(.failure(error))
                    return
                }
                
                let emails = messages?.prefix(limit).map { Email(message: $0) } ?? []
                promise(.success(emails))
            }
        }.eraseToAnyPublisher()
    }
    
    func fetchEmailBody(email: Email) -> AnyPublisher<String, Error> {
        Future { [weak self] promise in
            guard let self = self else { return }
            let operation = self.session.fetchMessageOperation(withFolder: email.folderPath, uid: UInt32(email.messageId) ?? 0)
            
            operation?.start { error, message in
                if let error = error {
                    promise(.failure(error))
                    return
                }
                
                if let message = message {
                    promise(.success(message.htmlBody ?? message.plainTextBody ?? ""))
                } else {
                    promise(.failure(NSError(domain: "EmailService", code: -1, userInfo: [NSLocalizedDescriptionKey: "No message body found"])))
                }
            }
        }.eraseToAnyPublisher()
    }
    
    func fetchAttachments(for email: Email) -> AnyPublisher<[Attachment], Error> {
        Future { [weak self] promise in
            guard let self = self else { return }
            let operation = self.session.fetchMessageOperation(withFolder: email.folderPath, uid: UInt32(email.messageId) ?? 0)
            
            operation?.start { error, message in
                if let error = error {
                    promise(.failure(error))
                    return
                }
                
                if let message = message, let attachments = message.attachments() {
                    let attachmentModels = attachments.compactMap { $0 as? MCOAttachment }
                        .map { Attachment(part: $0, emailId: email.id) }
                    promise(.success(attachmentModels))
                } else {
                    promise(.success([]))
                }
            }
        }.eraseToAnyPublisher()
    }
    
    func downloadAttachment(_ attachment: Attachment) -> AnyPublisher<Data, Error> {
        Future { [weak self] promise in
            guard let self = self else { return }
            guard let email = self.emailRepository.getOne(id: attachment.emailId) else {
                promise(.failure(NSError(domain: "EmailService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Email not found"])))
                return
            }
            
            let operation = self.session.fetchMessageAttachmentOperation(
                withFolder: email.folderPath,
                uid: UInt32(email.messageId) ?? 0,
                partID: attachment.partId,
                encoding: MCOEncoding(rawValue: attachment.encoding)
            )
            
            operation?.start { error, data in
                if let error = error {
                    promise(.failure(error))
                } else if let data = data {
                    promise(.success(data))
                } else {
                    promise(.failure(NSError(domain: "EmailService", code: -1, userInfo: [NSLocalizedDescriptionKey: "No attachment data found"])))
                }
            }
        }.eraseToAnyPublisher()
    }
} 