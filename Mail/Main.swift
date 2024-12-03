import SwiftUI
import Combine
import RevenueCat
import OpenAI

struct ContentView: View {
    @StateObject private var chatApp: StateApp<ChatStateApp>
    @StateObject private var sentimentApp: StateApp<SentimentAnalysisApp>
    @StateObject private var conversationRepository: Repository<MessageThread>
    @StateObject private var messageRepository: Repository<Message>
    @StateObject private var fileImportApp: StateApp<FileImporterStateApp>

    private let coordinator: CoordinatorChatStateApp

    init() {
        let conversationRepository = Repository<MessageThread>(freshStart: true)
        let messageRepository = Repository<Message>(freshStart: true)
        _conversationRepository = StateObject(wrappedValue: conversationRepository)
        _messageRepository = StateObject(wrappedValue: messageRepository)

        let openAI = OpenAI(configuration: OpenAI.Configuration(token: Config.openAIKey))

        // Handles Sentiment (Maybe remove the message Repository)
        let helpersAI = SentimentAnalysisApp.Helpers(
            openAI: openAI,
            messageRepository: messageRepository,
            conversationRepository: conversationRepository
        )
        let sentimentApp = StateApp<SentimentAnalysisApp>(.init(), helpers: helpersAI)
        _sentimentApp = StateObject(wrappedValue: sentimentApp)

        // Handles file importing from Whatsapp
        let helpers = FileImporterStateApp.Helpers(
            fileManager: FileManager.default,
            dateFormatter: DateFormatter.whatsAppFormatter()
        )

        // Imports Whatsapp conversations
        let fileImporterApp = StateApp<FileImporterStateApp>(helpers: helpers)
        _fileImportApp = StateObject(wrappedValue: fileImporterApp)

        // Handles interop between state machines and global state
        let helpersChat = ChatStateApp.Helpers(
            conversationRepository: conversationRepository,
            messageRepository: messageRepository,
            sentimentApp: sentimentApp
        )
        let chatApp = StateApp<ChatStateApp>(.init(), helpers: helpersChat)
        _chatApp = StateObject(wrappedValue: chatApp)

        Purchases.logLevel = .info
        Purchases.configure(withAPIKey: "appl_dKAtnCemaGgNFnTLaGbRVXVoLmk")

        coordinator = CoordinatorChatStateApp(
            chatStateApp: chatApp,
            conversationStateApp: conversationRepository.stateApp,
            messageStateApp: messageRepository.stateApp,
            sentimentStateApp: sentimentApp,
            fileImporterApp: fileImporterApp
        )
    }

    var body: some View {
        ConversationListView(conversationRepository: conversationRepository, messageRepository: messageRepository)
            .environmentObject(chatApp)
            .onAppear {
                chatApp.dispatch(.loadConversations)
            }
            .onOpenURL { url in
                fileImportApp.dispatch(.importFile(url))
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
