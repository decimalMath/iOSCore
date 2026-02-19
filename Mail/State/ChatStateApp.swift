import Foundation
import SwiftUI

enum ChatStateApp: AnyStateApp {
    struct EventContext {
        let conversationQueryBuilder: ModelBuilder<MessageThread>
        let messageQueryBuilder: ModelBuilder<Message>
    }

    struct EffectContext {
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
        case setConversationQuery(Query<MessageThread>)
        case setMessageQuery(Query<Message>)
        case saveImportedData(MessageThread, [Message])
    }

    static func initialState() -> State {
        return State()
    }

    static func handle(event: Input, with state: State, and context: EventContext) -> Next<State, Effect> {
        var newState = state
        switch event {
        case .conversationLoaded:
            newState.conversationLoaded = true
            return .update(state: newState)
        case .loadConversations:
            let query = context.conversationQueryBuilder
                .defaultQuery()
                .addSort(field: .timestamp, expression: "DESC")
            return .with(.setConversationQuery(query))
        case .selectConversation(let id):
            newState.selectedConversationId = id
            guard let id = id else { return .update(state: newState) }
            let query = context.messageQueryBuilder
                .defaultQuery()
                .addFilter(expression: "conversationId == \"\(id)\"")
                .addSort(field: .timestamp, expression: "ASC")
            newState.conversationLoaded = false
            return .init(state: newState, effects: [.setMessageQuery(query)])
        case .sendMessage(let content, let conversationId):
            return .init(state: state, effects: [.saveMessage(content: content, user: "me", role: .me, conversationId: conversationId)])
        case .messageSaved(_):
            return .none
        case .addSampleData:
            let (conversations, messages) = generateSampleData()
            return .init(state: state, effects: [.saveSampleData(conversations, messages)])
        case .addImportedData(let conversation, let messages):
            return .with(.saveImportedData(conversation, messages))
        }
    }

    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, EffectContext>) {
        switch effect {
        case .checkDataExists:
            let conversationCount = app.context.conversationRepository.stateApp.state.totalCount
            let messagesLoaded = app.context.messageRepository.stateApp.state.itemsLoaded

            if conversationCount == 0 && messagesLoaded {
                app.dispatch(event: .addSampleData)
            }
        case .saveMessage(let content, let username, let role, let conversationId):
            let message = Message(id: UUID(), role: role, user: username, content: content, timestamp: Date(), conversationId: conversationId)
            app.context.messageRepository.dispatch(.add(items: [message]))
            app.dispatch(event: .messageSaved(message: message))
        case .updateConversation(let conversation):
            app.context.conversationRepository.dispatch(.add(items: [conversation]))
        case .saveSampleData(let conversations, let messages):
            app.context.conversationRepository.dispatch(.add(items: conversations))
            app.context.messageRepository.dispatch(.add(items: messages))
        case .setConversationQuery(let query):
            app.context.conversationRepository.dispatch(.set(query: query))
        case .setMessageQuery(let query):
            app.context.messageRepository.dispatch(.set(query: query))
        case .saveImportedData(let conversation, let messages):
            app.context.conversationRepository.dispatch(.add(items: [conversation]))
            app.context.messageRepository.dispatch(.add(items: messages))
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
