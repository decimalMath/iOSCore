import SwiftUI
import StateApp
import Storage

struct ChatView: View {
    @EnvironmentObject var stateApp: StateApp<ChatStateApp>
    @ObservedObject var messageRepository: Repository<Message>

    let conversationId: UUID

    @State private var message = ""
    @State private var scrollToIndex: Int?

    var firstUser: String?

    private func isKnownUser(_ alias: String?) -> Bool {
        guard let alias else { return false }
        return alias == firstUser
    }

    var body: some View {
        VStack(spacing: 0) {
            ChatHistoryTable(
                data: messageRepository,
                content: { message in
                    ChatBubble(message: message)
                        .listRowSeparator(.hidden)
                        .id(message.id)
                },
                scrollToIndex: $scrollToIndex
            )
            .listStyle(PlainListStyle())
            .padding(0)
            .onAppear {
                scrollToLastMessage()
            }

            HStack {
                TextField("Type a message", text: $message)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .cornerRadius(20)
                    .textFieldStyle(.plain)

                Button(action: sendMessage) {
                    Text("Send")
                        .foregroundColor(.accentColor)
                }
            }
            .padding()
            .background(.ultraThinMaterial) // Adds blur effect to entire HStack
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sendMessage() {
        guard !message.isEmpty else { return }
        stateApp.dispatch(.sendMessage(content: message, conversationId: conversationId))
        message = ""
    }

    private func scrollToLastMessage() {
        scrollToIndex = messageRepository.endIndex
    }
}
