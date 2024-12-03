import Foundation
import SwiftUI
import Combine

public class CoordinatorChatStateApp: CoordinatorStateApp {

    init(
        chatStateApp: StateApp<ChatStateApp>,
        conversationStateApp: StateApp<RepositoryApp<MessageThread>>,
        messageStateApp: StateApp<RepositoryApp<Message>>,
        sentimentStateApp: StateApp<SentimentAnalysisApp>,
        fileImporterApp: StateApp<FileImporterStateApp>
    ) {
        super.init()

        // Connect conversationStateApp to messageStateApp
        connect(
            sourceApp: messageStateApp,
            targetApp: chatStateApp
        ) { input in
            switch input {
            case .setCache(_, _):
                return .conversationLoaded
            case .noData:
                return .addSampleData
            default:
                return nil
            }
        }

        // Handle file import from fileImporterApp to conversationStateApp and messageStateApp
        connect(
            sourceApp: fileImporterApp,
            targetApp: chatStateApp
        ) { input in
            switch input {
            case .setNewMessages(let conversation, let messages):
                return .addImportedData(conversation, messages)
            default:
                return nil
            }
        }

        // Handle file import from fileImporterApp to conversationStateApp and messageStateApp
        connect(
            sourceApp: chatStateApp,
            targetApp: sentimentStateApp
        ) { input in
            switch input {
            case .addImportedData(let conversation, let messages):
                return .performAnalysis(conversationId: conversation.id, messages: messages)
            case .messageSaved(let item):
                return .performQuestion(conversationId: item.conversationId, message: item)
            default:
                return nil
            }
        }
    }
}
