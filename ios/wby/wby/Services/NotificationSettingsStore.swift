import Foundation
import Observation

/// The notification settings of every place, by `NotificationPlace.id`.
@Observable
final class NotificationSettingsStore {
    private static let key = "notificationSettings"

    private let defaults: UserDefaults?
    private(set) var places: [String: PlaceNotificationSettings] = [:]

    /// Pass `nil` defaults to keep the settings in memory only.
    init(defaults: UserDefaults? = .standard, places: [String: PlaceNotificationSettings] = [:]) {
        self.defaults = defaults
        self.places = places
        if let data = defaults?.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: PlaceNotificationSettings].self, from: data)
        {
            self.places = saved
        }
    }

    var hasEnabledPlace: Bool {
        places.values.contains(where: \.isEnabled)
    }

    subscript(placeID placeID: String) -> PlaceNotificationSettings {
        get { places[placeID] ?? PlaceNotificationSettings() }
        set {
            guard newValue != self[placeID: placeID] else { return }
            places[placeID] = newValue
            save()
        }
    }

    /// Drops the settings of places that no longer exist.
    func prune(keeping placeIDs: Set<String>) {
        let kept = places.filter { placeIDs.contains($0.key) }
        guard kept.count != places.count else { return }
        places = kept
        save()
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(places) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
