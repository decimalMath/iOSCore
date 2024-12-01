import SwiftUI
import Kingfisher

struct ChatBubble: View {
    let message: Message

    @State private var isImageExpanded = false

    @Environment(\.colorScheme) var colorScheme

    // Keep track of username to color assignments
    private static var userColorIndices: [String: Int] = [:]
    private static var nextColorIndex = 0

    func messageStyle(for role: Role) -> (background: Color, foreground: Color) {
        // Base opacity adjustment for dark/light mode
        let baseOpacity = colorScheme == .dark ? 0.3 : 0.15

        // Vibrant Purple & White
        // Three distinct color pairs with good contrast
        let userColors: [(background: Color, foreground: Color)] = [
            (Color(hue: 0.75, saturation: 0.7, brightness: 0.9), .white),

            // Warm Coral & Dark Gray
            (Color(hue: 0.05, saturation: 0.8, brightness: 0.95), .white),
        ]

        switch role {
        case .user:
            if let username = message.user {
                // Get or assign a unique color index for this user
                let colorIndex: Int
                if let existingIndex = Self.userColorIndices[username] {
                    colorIndex = existingIndex
                } else {
                    // Assign next available color index
                    colorIndex = Self.nextColorIndex
                    Self.userColorIndices[username] = colorIndex
                    // Cycle through available colors
                    Self.nextColorIndex = (Self.nextColorIndex + 1) % userColors.count
                }
                let (baseColor, textColor) = userColors[colorIndex]

                return (
                    baseColor.opacity(baseOpacity + 0.4), // Increased opacity for better visibility
                    textColor
                )
            }
            return (Color(.systemGray6), .primary)

        case .me:
            // Personal messages - using a distinct blue
            return (
                Color(hue: 0.6, saturation: 0.8, brightness: 0.9),
                .white
            )

        case .ai:
            // AI responses - neutral tone with better contrast
            return colorScheme == .dark
                ? (Color(.systemGray4).opacity(0.3), .primary)
                : (Color(.systemGray4).opacity(0.2), .primary)
        }
    }

    var body: some View {
        HStack {
            if message.role == .me {
                Spacer()
            }

            if message.type == .image {
                imageContent
                    .onTapGesture {
                        isImageExpanded = true
                    }
                    .fullScreenCover(isPresented: $isImageExpanded) {
                        FullScreenImageView(imageURL: message.content)
                    }
            } else {
                textContent
                    .padding(10)
                    .background(messageStyle(for: message.role).background)
                    .foregroundColor(messageStyle(for: message.role).foreground)
                    .cornerRadius(10)
            }

            if message.role == .user || message.role == .ai {
                Spacer()
            }
        }
        .padding(5)  // Moved padding to the HStack for consistent spacing
    }

    private var textContent: some View {
        Text(message.content)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var imageContent: some View {
        Group {
            if let url = URL(string: message.content) {
                KFImage(url)
                    .resizable()
                    .placeholder {
                        ProgressView()
                            .frame(width: 200, height: 200)
                    }
                    .cancelOnDisappear(true)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 200, maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(radius: 5)
            } else {
                Image(systemName: "photo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 200)
                    .foregroundColor(.gray)
            }
        }
    }
}
