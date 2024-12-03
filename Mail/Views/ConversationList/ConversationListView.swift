import SwiftUI

struct ConversationListView: View {
    @EnvironmentObject var stateApp: StateApp<ChatStateApp>
    @ObservedObject var conversationRepository: Repository<MessageThread>
    @ObservedObject var messageRepository: Repository<Message>

    @State private var navigationPath = NavigationPath()

    @State private var showingDeleteAlert = false
    @State private var conversationToDelete: MessageThread?

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List(conversationRepository) { conversation in
                Button(action: {
                    stateApp.dispatch(.selectConversation(conversation.id))
                }) {
                    ConversationRow(conversation: conversation)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        conversationToDelete = conversation
                        showingDeleteAlert = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            .listStyle(PlainListStyle())
            .navigationTitle("Conversations")
            .navigationDestination(for: UUID.self) { id in
                ChatView(
                    messageRepository: messageRepository,
                    conversationId: id,
                    firstUser: messageRepository.count > 0 ? messageRepository[0].user : nil
                ).environmentObject(stateApp)
            }
            .alert("Delete Conversation?", isPresented: $showingDeleteAlert) {
                Button("Cancel", role: .cancel) {
                    conversationToDelete = nil
                }
                Button("Delete", role: .destructive) {
                    if let conversation = conversationToDelete {
                        withAnimation {
                            conversationRepository.dispatch(.remove(items: [conversation]))
                            DispatchQueue.main.async {
                                conversationToDelete = nil
                            }
                        }
                    }
                }
            } message: {
                Text("This action cannot be undone.")
            }
            .onAppear {
                stateApp.dispatch(.loadConversations)
            }
        }
        .onChange(of: messageRepository.stateApp.state) { oldState, newState in
            if !oldState.itemsLoaded && newState.itemsLoaded {
                stateApp.dispatch(.conversationLoaded)
            }
        }
        .onChange(of: stateApp.state) { oldState, newState in
            // Newly selected conversation and the messages are ready
            guard newState.conversationLoaded else { return }
            if newState.selectedConversationId != nil && newState.conversationLoaded {
                updateNavigationPath()
            }

            if newState.selectedConversationId == nil {
                updateNavigationPath()
            }
        }
    }

    private func updateNavigationPath() {
        if let id = stateApp.state.selectedConversationId {
            if navigationPath.count == 0 {
                navigationPath.append(id)
            }
        } else {
            navigationPath.removeLast(navigationPath.count)
        }
    }
}
