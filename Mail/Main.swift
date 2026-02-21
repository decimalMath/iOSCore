import SwiftUI
import Combine
import StateApp
import Storage

struct ContentView: View {
    @StateObject private var chatApp: StateApp<ChatStateApp>
    @StateObject private var conversationRepository: Repository<MessageThread>
    @StateObject private var messageRepository: Repository<Message>

    init() {
        let conversationRepository = Repository<MessageThread>(freshStart: true)
        let messageRepository = Repository<Message>(freshStart: true)
        _conversationRepository = StateObject(wrappedValue: conversationRepository)
        _messageRepository = StateObject(wrappedValue: messageRepository)

        let chatEventContext = ChatStateApp.EventContext(
            defaultConversationQuery: conversationRepository.defaultQuery(),
            defaultMessageQuery: messageRepository.defaultQuery()
        )
        let chatEffectContext = ChatStateApp.EffectContext(
            conversationRepository: conversationRepository,
            messageRepository: messageRepository
        )
        let chatApp = StateApp<ChatStateApp>(
            .init(),
            eventContext: chatEventContext,
            effectContext: chatEffectContext
        )
        _chatApp = StateObject(wrappedValue: chatApp)

        ChatCoordinator.wire(
            chatApp: chatApp,
            messageRepo: messageRepository
        )
    }

    var body: some View {
        ConversationListView(conversationRepository: conversationRepository, messageRepository: messageRepository)
            .environmentObject(chatApp)
            .onAppear {
                chatApp.dispatch(.loadConversations)
            }
    }
}

@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
