import Foundation
import ZipArchive
import UniformTypeIdentifiers
import CryptoKit
import Combine

extension DateFormatter {
    static func whatsAppFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy, HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }
}

enum FileImporterStateApp: AnyStateApp {
    struct Helpers {
        let fileManager: FileManager
        let dateFormatter: DateFormatter
    }

    enum Input {
        case importFile(URL)
        case fileImported(URL)
        case parseContent(String, URL) // Added URL for import directory
        case setNewMessages(MessageThread, [Message])
    }

    struct State: Equatable, Codable {
        var importedFileURL: URL?
        var newConversation: MessageThread?
        var newMessages: [Message]
    }

    enum Effect: Equatable {
        case handleIncomingFile(URL)
        case parseContent(String, URL) // Added URL for import directory
    }

    static func initialState() -> State {
        return State(newMessages: [])
    }

    static func handle(event: Input, with state: State, and helpers: Helpers) -> Next<State, Effect> {
        switch event {
        case .importFile(let url):
            return .with(.handleIncomingFile(url))

        case .fileImported(let url):
            var newState = state
            newState.importedFileURL = url
            return .update(state: newState)

        case .parseContent(let content, let importDirectory):
            return .with(.parseContent(content, importDirectory))

        case .setNewMessages(let conversation, let messages):
            var newState = state
            newState.newMessages = messages
            newState.newConversation = conversation
            return .update(state: newState)
        }
    }

    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Helpers>) {
        switch effect {
        case .handleIncomingFile(let url):
            handleIncomingFile(url, with: app)

        case .parseContent(let content, let importDirectory):
            let (conversation, messages) = parse(chatContent: content, importDirectory: importDirectory, with: app.helpers)
            app.dispatch(event: .setNewMessages(conversation, messages))
        }
    }

    private static func handleIncomingFile(_ url: URL, with app: AnyDispatch<Input, Helpers>) {
        let fileManager = app.helpers.fileManager
        let tempZipURL = fileManager.temporaryDirectory.appendingPathComponent(url.lastPathComponent)

        do {
            if fileManager.fileExists(atPath: tempZipURL.path) {
                try fileManager.removeItem(at: tempZipURL)
            }
            try fileManager.copyItem(at: url, to: tempZipURL)

            guard let documentsDirectory = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
                throw NSError(domain: "FileImporterStateApp", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to access Documents directory"])
            }

            let destinationDirectory = documentsDirectory.appendingPathComponent(UUID().uuidString)
            try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true, attributes: nil)

            if SSZipArchive.unzipFile(atPath: tempZipURL.path, toDestination: destinationDirectory.path) {
                app.dispatch(event: .fileImported(destinationDirectory))

                try fileManager.removeItem(at: tempZipURL)
                try fileManager.removeItem(at: url)

                print("File successfully imported, unzipped, and original removed.")
                let chatFile = destinationDirectory.appendingPathComponent("_chat.txt")
                debugPrintDirectoryContents(at: destinationDirectory.path)
                let chatContent = try String(contentsOfFile: chatFile.path, encoding: .utf8)
                app.dispatch(event: .parseContent(chatContent, destinationDirectory))
            } else {
                throw NSError(domain: "FileImporterStateApp", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to unzip file"])
            }
        } catch {
            print("Error handling file: \(error)")
        }
    }

    private static func parseAttachment(_ content: String) -> (filename: String, type: MessageType)? {
        // Match WhatsApp attachment format: <attached: filename>
        let pattern = #"<attached: ([\w-]+\.(jpg|opus|mp4|pdf|doc|docx))>"#

        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)) else {
            return nil
        }

        let filenameRange = Range(match.range(at: 1), in: content)!
        let filename = String(content[filenameRange])

        // Determine type from filename
        let type: MessageType
        if filename.contains("PHOTO") || filename.hasSuffix(".jpg") || filename.hasSuffix(".jpeg") {
            type = .image
        } else if filename.contains("AUDIO") || filename.hasSuffix(".opus") {
            type = .audio
        } else if filename.contains("VIDEO") || filename.hasSuffix(".mp4") {
            type = .video
        } else {
            type = .document
        }

        return (filename, type)
    }

    private static func parse(chatContent: String, importDirectory: URL, with helpers: Helpers) -> (MessageThread, [Message]) {
            let lines = chatContent.components(separatedBy: .newlines)
            var messages: [Message] = []
            let dateFormatter = helpers.dateFormatter
            var participants = Set<String>()

            // First pass: collect participants
            for line in lines {
                if line.isEmpty { continue }
                // Updated regex pattern to match WhatsApp date format
                if let range = line.range(of: "\\[\\d{2}\\.\\d{2}\\.\\d{4}, \\d{2}:\\d{2}:\\d{2}\\]", options: .regularExpression) {
                    let contentStartIndex = line.index(after: range.upperBound)
                    let content = String(line[contentStartIndex...]).trimmingCharacters(in: .whitespaces)
                    let components = content.components(separatedBy: ": ")
                    if components.count >= 2 {
                        let user = components[0].trimmingCharacters(in: .whitespaces)
                        participants.insert(user)
                    }
                }
            }

            let sortedParticipants = participants.sorted().joined(separator: ",")
            let conversationId = generateUUID(from: sortedParticipants)

            var lastMessage = ""
            var lastTimestamp = Date(timeIntervalSince1970: 0)

            // Second pass: parse messages with attachments
            for line in lines {
                if line.isEmpty { continue }

                // Updated regex pattern to match WhatsApp date format
                if let range = line.range(of: "\\[\\d{2}\\.\\d{2}\\.\\d{4}, \\d{2}:\\d{2}:\\d{2}\\]", options: .regularExpression) {
                    let dateString = String(line[range]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                    if let date = dateFormatter.date(from: dateString) {
                        let contentStartIndex = line.index(after: range.upperBound)
                        let content = String(line[contentStartIndex...]).trimmingCharacters(in: .whitespaces)
                        let components = content.components(separatedBy: ": ")

                        if components.count >= 2 {
                            let user = components[0].trimmingCharacters(in: .whitespaces)
                            let messageContent = components[1...].joined(separator: ": ").trimmingCharacters(in: .whitespaces)

                            // Check for attachment
                            var messageType: MessageType = .text
                            var finalContent = messageContent

                            if let attachmentInfo = parseAttachment(messageContent) {
                                // Look for the attachment file in the import directory
                                let attachmentURL = importDirectory.appendingPathComponent(attachmentInfo.filename)
                                if helpers.fileManager.fileExists(atPath: attachmentURL.path) {
                                    finalContent = attachmentURL.absoluteString
                                }
                                messageType = attachmentInfo.type
                            }

                            // Create message identifier
                            let messageIdentifier = "\(date.timeIntervalSince1970)-\(user)-\(finalContent)"
                            let messageId = generateUUID(from: messageIdentifier)

                            let message = Message(
                                id: messageId,
                                role: .user,
                                user: user,
                                content: finalContent,
                                timestamp: date,
                                conversationId: conversationId,
                                type: messageType
                            )
                            messages.append(message)

                            lastMessage = messageContent
                            lastTimestamp = date
                        }
                    } else {
                        print("Failed to parse date: \(dateString)")
                    }
                } else {
                    // Continuation of previous message
                    if var lastMessage = messages.last, lastMessage.type == .text {
                        lastMessage.content += "\n" + line
                        let updatedIdentifier = "\(lastMessage.timestamp.timeIntervalSince1970)-\(lastMessage.user ?? "AI")-\(lastMessage.content)"
                        let updatedId = generateUUID(from: updatedIdentifier)
                        lastMessage.id = updatedId
                        messages[messages.count - 1] = lastMessage
                    }
                }
            }

            let conversation = MessageThread(
                id: conversationId,
                name: sortedParticipants,
                lastMessage: lastMessage,
                timestamp: lastTimestamp,
                unreadCount: 0
            )

            return (conversation, messages)
        }
    private static func generateUUID(from identifier: String) -> UUID {
        let hash = SHA256.hash(data: identifier.data(using: .utf8)!)
        let hashData = Data(hash)
        return UUID(uuid: (
            hashData[0], hashData[1], hashData[2], hashData[3],
            hashData[4], hashData[5], hashData[6], hashData[7],
            hashData[8], hashData[9], hashData[10], hashData[11],
            hashData[12], hashData[13], hashData[14], hashData[15]
        ))
    }

    private static func debugPrintDirectoryContents(at path: String) {
        do {
            let items = try FileManager.default.contentsOfDirectory(atPath: path)
            print("Contents of \(path):")
            for (index, item) in items.enumerated() {
                print("  \(index + 1). \(item)")
            }
        } catch {
            print("Error reading directory: \(error.localizedDescription)")
        }
    }
}
