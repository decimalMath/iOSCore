import SwiftUI
import Combine
import RevenueCat
import OpenAI

struct ContentView: View {
    @StateObject private var chatApp: StateApp<ChatStateApp>
    @StateObject private var sentimentApp: StateApp<SentimentAnalysisApp>
    @StateObject private var conversationRepository: Repository<MessageThread>
    @StateObject private var messageRepository: Repository<Message>
    @StateObject private var emaiStateApp: StateApp<EmailStateApp>


    private let coordinator: CoordinatorChatStateApp

    init() {
        let conversationRepository = Repository<MessageThread>(freshStart: true)
        let messageRepository = Repository<Message>(freshStart: true)
        _conversationRepository = StateObject(wrappedValue: conversationRepository)
        _messageRepository = StateObject(wrappedValue: messageRepository)

        let openAI = OpenAI(configuration: OpenAI.Configuration(token: Config.openAIKey))

        let sentimentEffectContext = SentimentAnalysisApp.EffectContext(
            openAI: openAI,
            messageRepository: messageRepository,
            conversationRepository: conversationRepository
        )
        let sentimentApp = StateApp<SentimentAnalysisApp>(.init(), effectContext: sentimentEffectContext)
        _sentimentApp = StateObject(wrappedValue: sentimentApp)

        let chatEventContext = ChatStateApp.EventContext(
            conversationQueryBuilder: conversationRepository.modelBuilder,
            messageQueryBuilder: messageRepository.modelBuilder
        )
        let chatEffectContext = ChatStateApp.EffectContext(
            conversationRepository: conversationRepository,
            messageRepository: messageRepository,
            sentimentApp: sentimentApp
        )
        let chatApp = StateApp<ChatStateApp>(
            .init(),
            eventContext: chatEventContext,
            effectContext: chatEffectContext
        )
        _chatApp = StateObject(wrappedValue: chatApp)

        Purchases.logLevel = .info
        Purchases.configure(withAPIKey: "appl_dKAtnCemaGgNFnTLaGbRVXVoLmk")

        coordinator = CoordinatorChatStateApp(
            chatStateApp: chatApp,
            conversationStateApp: conversationRepository.stateApp,
            messageStateApp: messageRepository.stateApp,
            sentimentStateApp: sentimentApp
        )
        
        let emailEffectContext = EmailStateApp.EffectContext(
            emailService: EmailService(
                host: "imap.gmail.com",
                port: 993,
                username: "testingImapper@gmail.com",
                password: "jyqdaq-sonqyv-hosDa9"
            ),
            emailRepository: Repository<Email>()
        )
        let emailApp = StateApp<EmailStateApp>(.init(), effectContext: emailEffectContext)
        _emaiStateApp = StateObject(wrappedValue: emailApp)
        
        emailApp.dispatch(.connect)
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
