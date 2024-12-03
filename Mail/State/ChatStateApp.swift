import Foundation
import SwiftUI

enum ChatStateApp: AnyStateApp {
    struct Helpers {
        let conversationRepository: Repository<MessageThread>
        let messageRepository: Repository<Message>
        let sentimentApp: StateApp<SentimentAnalysisApp>
    }

    enum Input {
        case loadConversations
        case selectConversation(UUID?)
        case conversationLoaded
        case sendMessage(content: String, conversationId: UUID)
        case messageSaved(message: Message)
        case addSampleData
        case addImportedData(MessageThread, [Message])
    }

    struct State: Equatable, Codable {
        var selectedConversationId: UUID?
        var conversationLoaded: Bool = false
    }

    enum Effect: Equatable {
        case saveMessage(content: String, user: String, role: Role, conversationId: UUID)
        case updateConversation(MessageThread)
        case saveSampleData([MessageThread], [Message])
        case checkDataExists
    }

    static func initialState() -> State {
        return State()
    }

    static func handle(event: Input, with state: State, and helpers: Helpers) -> Next<State, Effect> {
        var newState = state
        switch event {
        case .conversationLoaded:
            newState.conversationLoaded = true
            return .update(state: newState)
        case .loadConversations:
            // Dispatch an event to reload items asynchronously from the repository
            let query = helpers.conversationRepository.modelBuilder
                .defaultQuery()
                .addSort(field: .timestamp, expression: "DESC")

            helpers.conversationRepository.dispatch(.set(query: query))

            return .none
        case .selectConversation(let id):
            newState.selectedConversationId = id
            guard let id = id else { return .update(state: newState) }
            // Set a query for the messages related to the conversationId
            let query = helpers.messageRepository.modelBuilder
                .defaultQuery()
                .addFilter(expression: "conversationId == \"\(id)\"")
                .addSort(field: .timestamp, expression: "ASC")

            helpers.messageRepository.dispatch(.set(query: query))

            newState.conversationLoaded = false
            return .update(state: newState)
        case .sendMessage(let content, let conversationId):
            return .init(state: state, effects: [.saveMessage(content: content, user: "me", role: .me,conversationId: conversationId)])
        case .messageSaved(_):
            return .none
        case .addSampleData:
            let (conversations, messages) = generateSampleData()
            return .init(state: state, effects: [.saveSampleData(conversations, messages)])
        case .addImportedData(let conversation, let messages):
            helpers.conversationRepository.dispatch(.add(items: [conversation]))
            helpers.messageRepository.dispatch(.add(items: messages))
            return .none
        }
    }

    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Helpers>) {
        switch effect {
        case .checkDataExists:
            let conversationCount = app.helpers.conversationRepository.stateApp.state.totalCount
            let messagesLoaded = app.helpers.messageRepository.stateApp.state.itemsLoaded

            if conversationCount == 0 && messagesLoaded {
                app.dispatch(event: .addSampleData)
            }
        case .saveMessage(let content, let username, let role, let conversationId):
            let message = Message(id: UUID(), role: role, user: username, content: content, timestamp: Date(), conversationId: conversationId)
            app.helpers.messageRepository.dispatch(.add(items: [message]))
            app.dispatch(event: .messageSaved(message: message))
        case .updateConversation(let conversation):
            app.helpers.conversationRepository.dispatch(.add(items: [conversation]))
        case .saveSampleData(let conversations, let messages):
            app.helpers.conversationRepository.dispatch(.add(items: conversations))
            app.helpers.messageRepository.dispatch(.add(items: messages))
        }
    }

    static func generateSampleData() -> ([MessageThread], [Message]) {
        let conversation1 = MessageThread(
            id: UUID(),
            name: "John Doe",
            lastMessage: "See you tomorrow!",
            timestamp: Date().addingTimeInterval(-3600),
            unreadCount: 0,
            tags: "playful, supportive, affectionate"  // Friendly, positive exchange about meeting up
        )

        let conversation2 = MessageThread(
            id: UUID(),
            name: "Alice Smith",
            lastMessage: "Thanks for your help!",
            timestamp: Date().addingTimeInterval(-86400),
            unreadCount: 0,
            tags: "supportive, concerned, neutral"  // Technical discussion with helpful resolution
        )

        let messages1 = [
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "Hey, how's it going?",
                    timestamp: Date().addingTimeInterval(-7200),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "me",
                    content: "I'm doing well, thanks! How about you?",
                    timestamp: Date().addingTimeInterval(-7100),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "Great! Are we still on for tomorrow?",
                    timestamp: Date().addingTimeInterval(-7000),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "me",
                    content: "Absolutely! Looking forward to it.",
                    timestamp: Date().addingTimeInterval(-6900),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "Awesome! See you tomorrow!",
                    timestamp: Date().addingTimeInterval(-6800),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "me",
                    content: "See you tomorrow!",
                    timestamp: Date().addingTimeInterval(-3600),
                    conversationId: conversation1.id),
            Message(id: UUID(),
                    user: "me",
                    content: "Hi Alice, do you have a moment to discuss the project?",
                    timestamp: Date().addingTimeInterval(-172800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "Sure, what do you need?",
                    timestamp: Date().addingTimeInterval(-171800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "me",
                    content: "I'm having trouble with the database integration. Any tips?",
                    timestamp: Date().addingTimeInterval(-170800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "Have you tried using the new ORM library? It might simplify things.",
                    timestamp: Date().addingTimeInterval(-169800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "me",
                    content: "I'll give that a try. Thanks for the suggestion!",
                    timestamp: Date().addingTimeInterval(-168800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "someoneElse",
                    content: "No problem! Let me know if you need anything else.",
                    timestamp: Date().addingTimeInterval(-167800),
                    conversationId: conversation2.id),
            Message(id: UUID(),
                    user: "me",
                    content: "Thanks for your help!",
                    timestamp: Date().addingTimeInterval(-86400),
                    conversationId: conversation2.id)
        ]

        return ([conversation1, conversation2], messages1)
    }
}
