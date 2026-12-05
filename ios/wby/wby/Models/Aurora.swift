import Foundation
import SwiftUI

/// A step on the aurora activity scale used by `/v1/aurora`.
nonisolated enum AuroraLevel: String, Codable, Sendable, Comparable, CaseIterable {
    case none
    case low
    case medium
    case high
    case veryHigh = "very_high"

    var rank: Int {
        switch self {
        case .none: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        case .veryHigh: 4
        }
    }

    static func < (lhs: AuroraLevel, rhs: AuroraLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    var title: String {
        switch self {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .veryHigh: "Very High"
        }
    }

    var color: Color {
        switch self {
        case .none: .secondary
        case .low: .green
        case .medium: .yellow
        case .high: .orange
        case .veryHigh: .red
        }
    }
}

/// Aurora chance at one place from `/v1/aurora`: the magnetometer nowcast,
/// NOAA's next-hour OVATION and the Kp forecast for the coming nights.
/// `activity` is what the sources measure or forecast, `chance` what darkness
/// and cloud let through.
nonisolated struct AuroraResponse: Codable, Sendable {
    nonisolated struct Sky: Codable, Sendable {
        let sunElevation: Double
        let cloudCover: Double?

        var isDark: Bool { sunElevation < -6 }
        var isOvercast: Bool { (cloudCover ?? 0) >= 90 }

        enum CodingKeys: String, CodingKey {
            case sunElevation = "sun_elevation"
            case cloudCover = "cloud_cover"
        }
    }

    nonisolated struct Station: Codable, Sendable, Identifiable {
        let code: String
        let name: String
        let r: Double
        let lowerThreshold: Double
        let upperThreshold: Double
        let observedAt: Date

        var id: String { code }

        enum CodingKeys: String, CodingKey {
            case code, name, r
            case lowerThreshold = "lower_threshold"
            case upperThreshold = "upper_threshold"
            case observedAt = "observed_at"
        }
    }

    nonisolated struct Now: Codable, Sendable {
        let observedAt: Date
        let activity: AuroraLevel
        let chance: AuroraLevel
        let sky: Sky
        let stations: [Station]

        enum CodingKeys: String, CodingKey {
            case activity, chance, sky, stations
            case observedAt = "observed_at"
        }
    }

    nonisolated struct NextHour: Codable, Sendable {
        let observedAt: Date
        let forecastAt: Date
        let probability: Double
        let activity: AuroraLevel
        let chance: AuroraLevel
        let sky: Sky

        enum CodingKeys: String, CodingKey {
            case probability, activity, chance, sky
            case observedAt = "observed_at"
            case forecastAt = "forecast_at"
        }
    }

    nonisolated struct Hour: Codable, Sendable, Identifiable {
        let time: Date
        let kp: Double
        let predicted: Bool
        let activity: AuroraLevel
        let chance: AuroraLevel
        let sky: Sky

        var id: Date { time }
    }

    nonisolated struct Night: Codable, Sendable, Identifiable {
        let date: String
        let darkHours: Int
        let activity: AuroraLevel
        let chance: AuroraLevel
        let bestHour: Date?
        let hours: [Hour]

        var id: String { date }

        enum CodingKeys: String, CodingKey {
            case date, activity, chance, hours
            case darkHours = "dark_hours"
            case bestHour = "best_hour"
        }
    }

    nonisolated struct HistoryStation: Codable, Sendable {
        let code: String
        let name: String
        let lowerThreshold: Double
        let upperThreshold: Double

        enum CodingKeys: String, CodingKey {
            case code, name
            case lowerThreshold = "lower_threshold"
            case upperThreshold = "upper_threshold"
        }
    }

    nonisolated struct HistoryValue: Codable, Sendable, Identifiable {
        let time: Date
        let r: Double

        var id: Date { time }
    }

    nonisolated struct History: Codable, Sendable {
        let station: HistoryStation
        let values: [HistoryValue]
    }

    let geomagneticLatitude: Double
    let kpThreshold: Int
    let timezone: String
    let now: Now?
    let nextHour: NextHour?
    let nights: [Night]
    let history: History?

    enum CodingKeys: String, CodingKey {
        case timezone, now, nights, history
        case geomagneticLatitude = "geomagnetic_latitude"
        case kpThreshold = "kp_threshold"
        case nextHour = "next_hour"
    }

    /// Whether darkness reaches the place now or on any coming night; false
    /// under the midnight sun, when the card stays hidden.
    var hasDarkness: Bool {
        now?.sky.isDark == true || nights.contains { $0.darkHours > 0 }
    }
}

enum AuroraText {
    /// One line on the aurora now: the chance, or what hides the activity.
    static func nowSentence(_ now: AuroraResponse.Now?) -> String {
        guard let now else { return "No magnetometer data right now." }
        if now.chance > .none {
            return now.chance >= .medium
                ? "Good time to look north."
                : "Aurora possible now, likely faint."
        }
        guard now.activity > .none else { return "No aurora activity right now." }
        let activity = "\(now.activity.title) activity"
        if !now.sky.isDark { return "\(activity), but it's too light out." }
        if now.sky.isOvercast { return "\(activity), but clouds cover the sky." }
        return "\(activity), but clouds and twilight hide it."
    }

    static func nightLabel(_ night: AuroraResponse.Night, index: Int, timeZone: TimeZone) -> String {
        if index == 0 { return "Tonight" }
        guard let date = APIDay.date(night.date, in: timeZone) else { return night.date }
        weekdayFormatter.timeZone = timeZone
        return weekdayFormatter.string(from: date)
    }

    static func time(_ date: Date, timeZone: TimeZone) -> String {
        timeFormatter.timeZone = timeZone
        return timeFormatter.string(from: date)
    }

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()
}
