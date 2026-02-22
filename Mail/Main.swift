import SwiftUI
import StateApp
import Storage

struct ContentView: View {
    @State private var chatApp: StateApp<ChatStateApp>
    @State private var conversationRepository: Repository<MessageThread>
    @State private var messageRepository: Repository<Message>

    init() {
        let conversationRepository = Repository<MessageThread>(freshStart: true)
        let messageRepository = Repository<Message>(freshStart: true)
        _conversationRepository = State(wrappedValue: conversationRepository)
        _messageRepository = State(wrappedValue: messageRepository)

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
        _chatApp = State(wrappedValue: chatApp)

        ChatCoordinator.wire(
            chatApp: chatApp,
            messageRepo: messageRepository
        )
    }

    var body: some View {
        ConversationListView(
            stateApp: chatApp,
            conversationRepository: conversationRepository,
            messageRepository: messageRepository
        )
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
