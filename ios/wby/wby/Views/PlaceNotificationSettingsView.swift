import SwiftUI

/// What one place notifies about.
struct PlaceNotificationSettingsView: View {
    let place: NotificationPlace
    @Bindable var store: NotificationSettingsStore
    let push: PushNotifications

    var body: some View {
        Form {
            WarningNotificationSection(
                isOn: $store[placeID: place.id].warnings,
                severity: $store[placeID: place.id].warningSeverity,
                marine: $store[placeID: place.id].marineWarnings
            )
            RainNotificationSection(
                starting: $store[placeID: place.id].rainStarting,
                stopping: $store[placeID: place.id].rainStopping
            )
            AuroraNotificationSection(
                isOn: $store[placeID: place.id].aurora,
                level: $store[placeID: place.id].auroraLevel
            )
            SummaryNotificationSection(
                isOn: $store[placeID: place.id].dailySummary,
                time: $store[placeID: place.id].summaryTime
            )

            if place.isCurrentLocation, place.latitude == nil {
                Section {
                    Text("Notifications for My Location begin once the app has found your location.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: store[placeID: place.id].isEnabled) { _, enabled in
            guard enabled else { return }
            Task {
                await push.requestAuthorizationIfNeeded()
            }
        }
    }
}

#Preview {
    var settings = PlaceNotificationSettings()
    settings.warnings = true
    settings.aurora = true
    settings.dailySummary = true
    let place = NotificationPlace(FavoriteLocation.previewHelsinki)
    let store = NotificationSettingsStore(defaults: nil, places: [place.id: settings])
    return NavigationStack {
        PlaceNotificationSettingsView(place: place, store: store, push: PushNotifications(settings: store))
    }
}
