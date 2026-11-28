import SwiftUI
#if os(iOS)
import UIKit
#endif

struct LocationUnavailableView: View {
    let isDenied: Bool
    let didFail: Bool

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack {
            if isDenied {
                ContentUnavailableView {
                    Label("Location Access Off", systemImage: "location.slash")
                } description: {
                    Text("Allow location access in Settings to see weather here.")
                } actions: {
                    Button("Open Settings") {
                        if let url = Self.settingsURL {
                            openURL(url)
                        }
                    }
                }
            } else if didFail {
                ContentUnavailableView(
                    "Location Unavailable",
                    systemImage: "location.slash",
                    description: Text(PlatformText.retryHint)
                )
            } else {
                ProgressView("Finding your location...")
                    .tint(.primary)
                    .foregroundStyle(.primary)
                    .padding(.top, 100)
            }
        }
    }

    private static var settingsURL: URL? {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
        #endif
    }
}

#Preview("Locating") {
    LocationUnavailableView(isDenied: false, didFail: false)
}

#Preview("Denied") {
    LocationUnavailableView(isDenied: true, didFail: false)
}

#Preview("Failed") {
    LocationUnavailableView(isDenied: false, didFail: true)
}
