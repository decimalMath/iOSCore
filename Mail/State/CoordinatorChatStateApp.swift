import Foundation

enum ChatCoordinator {
    static func wire(
        chatApp: StateApp<ChatStateApp>,
        messageApp: StateApp<RepositoryApp<Message>>
    ) {
        messageApp.forward(to: chatApp) { input in
            switch input {
            case .setCache: return .conversationLoaded
            case .noData:   return .addSampleData
            default:        return nil
            }
        }
    }
}
