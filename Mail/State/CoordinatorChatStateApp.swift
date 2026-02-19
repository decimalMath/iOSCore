import Foundation

enum ChatCoordinator {
    static func wire(
        chatApp: StateApp<ChatStateApp>,
        messageApp: StateApp<RepositoryApp<Message>>,
        sentimentApp: StateApp<SentimentAnalysisApp>
    ) {
        messageApp.forward(to: chatApp) { input in
            switch input {
            case .setCache: return .conversationLoaded
            case .noData:   return .addSampleData
            default:        return nil
            }
        }

        chatApp.forward(to: sentimentApp) { input in
            switch input {
            case .addImportedData(let conversation, let messages):
                return .performAnalysis(conversationId: conversation.id, messages: messages)
            case .messageSaved(let item):
                return .performQuestion(conversationId: item.conversationId, message: item)
            default: return nil
            }
        }
    }
}
