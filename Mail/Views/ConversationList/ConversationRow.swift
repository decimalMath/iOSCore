import SwiftUI

struct ConversationRow: View {
    let conversation: MessageThread

    private func getTagColor(_ tag: String) -> Color {
        switch tag.lowercased() {
        case String(describing: SentimentType.affectionate): return .pink
        case String(describing: SentimentType.supportive): return .green
        case String(describing: SentimentType.playful): return .orange
        case String(describing: SentimentType.neutral): return .gray
        case String(describing: SentimentType.stressed): return .yellow
        case String(describing: SentimentType.frustrated): return .red
        case String(describing: SentimentType.concerned): return .purple
        case String(describing: SentimentType.conflicted): return .blue
        case String(describing: SentimentType.manipulative): return .indigo
        case String(describing: SentimentType.threatening): return .red
        case String(describing: SentimentType.fake): return .gray
        default: return .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(conversation.name)
                        .font(.headline)
                    Text(conversation.lastMessage)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(formatDate(conversation.timestamp))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if conversation.unreadCount > 0 {
                        Text("\(conversation.unreadCount)")
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(5)
                            .background(Color.blue)
                            .clipShape(Circle())
                    }
                }
            }

            if let tags = conversation.tags?.components(separatedBy: ",").prefix(3) {
                HStack(spacing: 8) {
                    ForEach(Array(tags), id: \.self) { tag in
                        let trimmedTag = tag.trimmingCharacters(in: .whitespaces)
                        Text(trimmedTag.capitalized)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                getTagColor(trimmedTag)
                                    .opacity(0.2)
                            )
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(getTagColor(trimmedTag).opacity(0.3), lineWidth: 1)
                            )
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// Preview Provider
struct ConversationRow_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            // Light mode preview
            ConversationRow(conversation: MessageThread(
                id: UUID(),
                name: "John Doe",
                lastMessage: "Hey, how are you?",
                timestamp: Date(),
                unreadCount: 2,
                tags: "affectionate, supportive, playful"
            ))
            .previewLayout(.sizeThatFits)
            .padding()

            // Dark mode preview
            ConversationRow(conversation: MessageThread(
                id: UUID(),
                name: "Jane Smith",
                lastMessage: "Can we talk?",
                timestamp: Date(),
                unreadCount: 0,
                tags: "concerned, stressed, conflicted"
            ))
            .previewLayout(.sizeThatFits)
            .padding()
            .preferredColorScheme(.dark)
        }
    }
}
