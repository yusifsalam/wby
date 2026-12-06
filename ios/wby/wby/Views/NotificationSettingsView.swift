import SwiftUI

/// The places notifications can be set up for, each leading to its own
/// settings.
struct NotificationSettingsView: View {
    let places: [NotificationPlace]
    let push: PushNotifications

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            if push.authorization == .denied {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Notifications Are Off", systemImage: "bell.slash")
                        Text("Allow notifications for this app in Settings to receive the ones switched on here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }

            Section {
                ForEach(places) { place in
                    NavigationLink {
                        PlaceNotificationSettingsView(place: place, store: push.settings, push: push)
                    } label: {
                        NotificationPlaceRow(
                            name: place.name,
                            isCurrentLocation: place.isCurrentLocation,
                            kinds: push.settings[placeID: place.id].enabledKinds
                        )
                    }
                }
            } footer: {
                Text("Each place has its own notifications. The first is where the app last found you, and it updates when you open the app.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await push.refreshAuthorization()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await push.refreshAuthorization()
            }
        }
    }
}

#Preview {
    var home = PlaceNotificationSettings()
    home.warnings = true
    home.rainStarting = true
    let favorites = FavoriteLocation.weatherMapPreviewFavorites
    let store = NotificationSettingsStore(defaults: nil, places: [favorites[0].id.uuidString: home])
    return NavigationStack {
        NotificationSettingsView(
            places: [.currentLocation(nil)] + favorites.map(NotificationPlace.init),
            push: PushNotifications(settings: store)
        )
    }
}
