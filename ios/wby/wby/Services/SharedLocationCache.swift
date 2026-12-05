import CoreLocation
import Foundation

nonisolated enum AppGroup {
    static let identifier = "group.fi.yusif.wby"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static var defaults: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }
}

nonisolated struct SharedLocation: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var placeName: String?
    var updatedAt: Date

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    func isNear(_ other: CLLocation) -> Bool {
        location.distance(from: other) <= SharedLocationCache.sameAreaMeters
    }

    func isRecent(at date: Date = Date()) -> Bool {
        date.timeIntervalSince(updatedAt) < SharedLocationCache.maxAge
    }
}

/// The app's last GPS fix and place name, shared with the widget through the
/// App Group so a widget without a fresh fix can still show the right place.
nonisolated enum SharedLocationCache {
    static let sameAreaMeters: CLLocationDistance = 2_000
    static let maxAge: TimeInterval = 24 * 60 * 60
    private static let key = "lastGPSLocation"

    static func load() -> SharedLocation? {
        guard let data = AppGroup.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SharedLocation.self, from: data)
    }

    /// Returns true when the stored place changed enough for widgets to reload.
    @discardableResult
    static func save(latitude: Double, longitude: Double, placeName: String?) -> Bool {
        let previous = load()
        let fix = CLLocation(latitude: latitude, longitude: longitude)
        let sameArea = previous?.isNear(fix) ?? false
        let name = placeName ?? (sameArea ? previous?.placeName : nil)
        let updated = SharedLocation(latitude: latitude, longitude: longitude, placeName: name, updatedAt: Date())
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        AppGroup.defaults?.set(data, forKey: key)
        return !sameArea || name != previous?.placeName
    }
}
