import SwiftUI

/// One place in the notification settings list, with what it has switched
/// on.
struct NotificationPlaceRow: View {
    let name: String
    let isCurrentLocation: Bool
    let kinds: [String]

    var body: some View {
        LabeledContent {
            Text(kinds.isEmpty ? "Off" : kinds.formatted(.list(type: .and, width: .narrow)))
                .lineLimit(1)
        } label: {
            Label {
                Text(name)
            } icon: {
                if isCurrentLocation {
                    Image(systemName: "location.fill")
                        .accessibilityLabel("My Location")
                } else {
                    Image(systemName: "mappin")
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

#Preview {
    Form {
        NotificationPlaceRow(name: "Kallio", isCurrentLocation: true, kinds: ["Warnings", "Rain"])
        NotificationPlaceRow(name: "Inari", isCurrentLocation: false, kinds: [])
    }
}
