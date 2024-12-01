import SwiftUI
import Kingfisher

struct FullScreenImageView: View {
    @Environment(\.dismiss) var dismiss
    let imageURL: String

    var body: some View {
        ZStack {
            Color.black.edgesIgnoringSafeArea(.all)

            if let url = URL(string: imageURL) {
                KFImage(url)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .edgesIgnoringSafeArea(.all)
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .foregroundColor(.white)
                            .padding()
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                    .padding()
                }
                Spacer()
            }
        }
        .onTapGesture {
            dismiss()
        }
    }
}
