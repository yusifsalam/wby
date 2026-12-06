import Foundation
import SwiftUI

/// FMI's warning color.
nonisolated enum WarningSeverity: String, Codable, Sendable, Comparable, CaseIterable {
    case yellow
    case orange
    case red

    var rank: Int {
        switch self {
        case .yellow: 1
        case .orange: 2
        case .red: 3
        }
    }

    static func < (lhs: WarningSeverity, rhs: WarningSeverity) -> Bool {
        lhs.rank < rhs.rank
    }

    var title: String {
        switch self {
        case .yellow: "Yellow"
        case .orange: "Orange"
        case .red: "Red"
        }
    }

    var color: Color {
        switch self {
        case .yellow: .yellow
        case .orange: .orange
        case .red: .red
        }
    }
}

/// The kind of weather a warning is about. Codes this version does not know
/// decode as `other`.
nonisolated enum WarningEvent: String, Codable, Sendable, CaseIterable {
    case wind
    case rain
    case thunderstorm
    case trafficWeather = "traffic_weather"
    case pedestrianSafety = "pedestrian_safety"
    case coldWeather = "cold_weather"
    case hotWeather = "hot_weather"
    case forestFireWeather = "forest_fire_weather"
    case uvNote = "uv_note"
    case seaWind = "sea_wind"
    case seaWaveHeight = "sea_wave_height"
    case seaWaterHeight = "sea_water_height"
    case seaIcing = "sea_icing"
    case seaThunderstorm = "sea_thunderstorm"
    case other

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WarningEvent(rawValue: raw) ?? .other
    }

    var symbolName: String {
        switch self {
        case .wind, .seaWind: "wind"
        case .rain: "cloud.heavyrain.fill"
        case .thunderstorm, .seaThunderstorm: "cloud.bolt.rain.fill"
        case .trafficWeather: "car.fill"
        case .pedestrianSafety: "figure.walk"
        case .coldWeather: "thermometer.snowflake"
        case .hotWeather: "thermometer.sun.fill"
        case .forestFireWeather: "flame.fill"
        case .uvNote: "sun.max.fill"
        case .seaWaveHeight: "water.waves"
        case .seaWaterHeight: "water.waves.and.arrow.up"
        case .seaIcing: "snowflake"
        case .other: "exclamationmark.triangle.fill"
        }
    }
}

/// One FMI warning for a place, from `/v1/warnings`. `id` stays the same
/// while FMI reissues the warning. `area` names the warned area that puts the
/// warning at the place; for a `marine` warning that is a sea area nearby.
nonisolated struct WeatherWarning: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let event: WarningEvent
    let severity: WarningSeverity
    let marine: Bool
    let title: String
    let headline: String
    let details: String
    let impacts: String?
    let area: String
    let onset: Date
    let expires: Date
    let issuedAt: Date
    let probability: Double?
    let causes: [String]
    let windSpeed: Double?
    let windDirection: Double?
    let precipitation: Double?
    let precipitationPeriod: String?
    let temperature: Double?
    let waveHeight: Double?
    let uvIndex: Double?

    func isInEffect(at date: Date) -> Bool {
        onset <= date && date < expires
    }

    enum CodingKeys: String, CodingKey {
        case id, event, severity, marine, title, headline, impacts, area, onset, expires
        case probability, causes, precipitation, temperature
        case details = "description"
        case issuedAt = "issued_at"
        case windSpeed = "wind_speed"
        case windDirection = "wind_direction"
        case precipitationPeriod = "precipitation_period"
        case waveHeight = "wave_height"
        case uvIndex = "uv_index"
    }
}

/// The warnings in force or coming for a place, land warnings first and the
/// most severe of each first.
nonisolated struct WarningsResponse: Codable, Sendable {
    let updatedAt: Date?
    let timezone: String
    let warnings: [WeatherWarning]

    /// The warnings that have not expired by `date`.
    func current(at date: Date) -> [WeatherWarning] {
        warnings.filter { $0.expires > date }
    }

    enum CodingKeys: String, CodingKey {
        case timezone, warnings
        case updatedAt = "updated_at"
    }
}

/// One named area of a warning on the map. Each polygon is a closed ring of
/// lat, lon pairs laid out flat.
nonisolated struct WarningArea: Codable, Sendable, Equatable {
    let name: String
    let polygons: [[Double]]
}

/// A warning with the areas it covers, from `/v1/map/warnings`. Its
/// `warning.area` names all of them.
nonisolated struct MapWarning: Decodable, Sendable, Identifiable, Equatable {
    let warning: WeatherWarning
    let areas: [WarningArea]

    var id: String { warning.id }

    init(warning: WeatherWarning, areas: [WarningArea]) {
        self.warning = warning
        self.areas = areas
    }

    init(from decoder: Decoder) throws {
        warning = try WeatherWarning(from: decoder)
        areas = try decoder.container(keyedBy: CodingKeys.self).decode([WarningArea].self, forKey: .areas)
    }

    /// Whether the warning applies at some point of the given hour-long or
    /// other span starting at `start`.
    func isInEffect(from start: Date, for duration: TimeInterval) -> Bool {
        warning.onset < start.addingTimeInterval(duration) && warning.expires > start
    }

    enum CodingKeys: String, CodingKey {
        case areas
    }
}

/// Every warning in force or coming, with its areas.
nonisolated struct WarningsMapResponse: Decodable, Sendable {
    let updatedAt: Date?
    let timezone: String
    let warnings: [MapWarning]

    enum CodingKeys: String, CodingKey {
        case timezone, warnings
        case updatedAt = "updated_at"
    }
}

enum WarningText {
    /// When the warning applies, relative to `now`: "Until 18.00" once in
    /// effect, "Today 17.00 – 23.00" or "Mon 23.00 – Wed 0.00" before that.
    static func validity(_ warning: WeatherWarning, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if warning.onset <= now {
            let end = calendar.isDate(warning.expires, inSameDayAs: now)
                ? time(warning.expires, timeZone: timeZone)
                : dayAndTime(warning.expires, timeZone: timeZone)
            return "Until \(end)"
        }
        let startsToday = calendar.isDate(warning.onset, inSameDayAs: now)
        let start = startsToday
            ? "Today \(time(warning.onset, timeZone: timeZone))"
            : dayAndTime(warning.onset, timeZone: timeZone)
        let end = calendar.isDate(warning.expires, inSameDayAs: warning.onset)
            ? time(warning.expires, timeZone: timeZone)
            : dayAndTime(warning.expires, timeZone: timeZone)
        return "\(start) – \(end)"
    }

    /// "Yellow wind warning for land areas", for labels read without color.
    static func spokenTitle(_ warning: WeatherWarning) -> String {
        "\(warning.severity.title) \(warning.title.prefix(1).lowercased())\(warning.title.dropFirst())"
    }

    /// "Freezing rain, snow" from the API's cause codes.
    static func causes(_ codes: [String]) -> String {
        let text = codes.map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func time(_ date: Date, timeZone: TimeZone) -> String {
        timeFormatter.timeZone = timeZone
        return timeFormatter.string(from: date)
    }

    static func dayAndTime(_ date: Date, timeZone: TimeZone) -> String {
        dayFormatter.timeZone = timeZone
        return "\(dayFormatter.string(from: date)) \(time(date, timeZone: timeZone))"
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()
}

extension WeatherWarning {
    static func preview(
        id: String = "1",
        event: WarningEvent = .wind,
        severity: WarningSeverity = .yellow,
        marine: Bool = false,
        title: String = "Wind warning for land areas",
        details: String = "Wind warning for land areas: Strong southwest wind, gusts 20 m/s in the afternoon and evening.",
        impacts: String? = "Trees may fall and cause power cuts.",
        area: String = "Uusimaa",
        startsIn: TimeInterval = -3600,
        lasts: TimeInterval = 8 * 3600,
        probability: Double? = 70,
        causes: [String] = [],
        windSpeed: Double? = 20,
        windDirection: Double? = 225
    ) -> WeatherWarning {
        let onset = Date().addingTimeInterval(startsIn)
        return WeatherWarning(
            id: id,
            event: event,
            severity: severity,
            marine: marine,
            title: title,
            headline: "\(severity.title) \(title.lowercased()): \(area)",
            details: details,
            impacts: impacts,
            area: area,
            onset: onset,
            expires: onset.addingTimeInterval(lasts),
            issuedAt: Date().addingTimeInterval(-7200),
            probability: probability,
            causes: causes,
            windSpeed: windSpeed,
            windDirection: windDirection,
            precipitation: nil,
            precipitationPeriod: nil,
            temperature: nil,
            waveHeight: nil,
            uvIndex: nil
        )
    }

    static let previewList: [WeatherWarning] = [
        .preview(id: "1", severity: .orange),
        .preview(
            id: "2", event: .trafficWeather, title: "Traffic weather warning",
            details: "Traffic weather warning: Bad road conditions because of snow from Monday night to Tuesday night.",
            impacts: "Traffic slows down and the risk of accidents is higher.",
            startsIn: 20 * 3600, lasts: 25 * 3600, probability: 20, causes: ["snow", "freezing_rain"],
            windSpeed: nil, windDirection: nil
        ),
        .preview(
            id: "3", event: .seaWind, marine: true, title: "Wind warning for sea areas",
            details: "Wind warning for sea areas: West to southwest gale 17 m/s in the evening.",
            impacts: "Possibly dangerous for recreational crafts and small boats.",
            area: "Western Gulf of Finland", startsIn: 5 * 3600, lasts: 6 * 3600, probability: 30,
            windSpeed: 17, windDirection: 248
        ),
    ]
}
