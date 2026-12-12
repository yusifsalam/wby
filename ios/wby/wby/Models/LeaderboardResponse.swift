import Foundation

nonisolated struct LeaderboardResponse: Codable {
    let timeframe: String
    let leaderboard: [LeaderboardEntry]
}

struct LeaderboardEntry: Codable, Identifiable {
    let type: String
    let stationName: String
    var municipality: String?
    let lat: Double?
    let lon: Double?
    let value: Double
    let unit: String
    let distanceKm: Double
    let observedAt: Date
    var low: Double?
    var high: Double?
    var lowAt: Date?
    var highAt: Date?
    var runnersUp: [LeaderboardEntry]?

    var id: String { type }

    var placeName: String {
        municipality ?? stationName
    }

    enum CodingKeys: String, CodingKey {
        case type, lat, lon, value, unit, low, high
        case stationName = "station_name"
        case municipality
        case distanceKm = "distance_km"
        case observedAt = "observed_at"
        case lowAt = "low_at"
        case highAt = "high_at"
        case runnersUp = "runners_up"
    }
}
