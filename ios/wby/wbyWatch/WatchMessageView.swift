import SwiftUI

struct WatchMessageView: View {
    let symbolName: String
    let title: String
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let retry {
                    Button("Try Again", action: retry)
                        .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 4)
        }
    }
}

#Preview {
    WatchMessageView(
        symbolName: "icloud.slash",
        title: "Weather unavailable",
        message: "Network error: The Internet connection appears to be offline.",
        retry: {}
    )
}
