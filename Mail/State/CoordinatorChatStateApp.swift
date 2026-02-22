import Foundation
import StateApp
import Storage

enum ChatCoordinator {
    static func wire(
        chatApp: StateApp<ChatStateApp>,
        messageRepo: Repository<Message>
    ) {
        messageRepo.forward(to: chatApp) { @Sendable input in
            switch input {
            case .setCache: return .conversationLoaded
            case .noData:   return .addSampleData
            default:        return nil
            }
        }
    }
}
