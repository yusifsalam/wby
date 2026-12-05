import Foundation

nonisolated enum WeatherPageLink {
    static let currentLocationID = "gps"

    static func url(locationID: String) -> URL {
        var components = URLComponents()
        components.scheme = "wby"
        components.host = "location"
        components.path = "/\(locationID)"
        return components.url!
    }

    static func locationID(from url: URL) -> String? {
        guard url.scheme == "wby", url.host() == "location" else { return nil }
        return url.pathComponents.dropFirst().first
    }
}
