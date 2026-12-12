import Foundation
import SwiftUI

/// A step on FMI's air quality index, 1 (good) to 5 (very poor).
nonisolated enum AirQualityLevel: String, Decodable, Sendable, Comparable, CaseIterable {
    case good
    case satisfactory
    case fair
    case poor
    case veryPoor = "very_poor"

    var rank: Int {
        switch self {
        case .good: 1
        case .satisfactory: 2
        case .fair: 3
        case .poor: 4
        case .veryPoor: 5
        }
    }

    static func < (lhs: AirQualityLevel, rhs: AirQualityLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    var title: String {
        switch self {
        case .good: "Good"
        case .satisfactory: "Satisfactory"
        case .fair: "Fair"
        case .poor: "Poor"
        case .veryPoor: "Very Poor"
        }
    }

    var color: Color {
        switch self {
        case .good: .green
        case .satisfactory: .yellow
        case .fair: .orange
        case .poor: .red
        case .veryPoor: .purple
        }
    }

    /// FMI's description of the level's health effects.
    var healthNote: String {
        switch self {
        case .good: "No known health effects."
        case .satisfactory: "Health effects are very unlikely."
        case .fair: "Health effects are unlikely."
        case .poor: "Health effects are possible for sensitive people."
        case .veryPoor: "Health effects are possible for sensitive groups."
        }
    }
}

nonisolated enum AirPollutant: String, Decodable, Sendable, CaseIterable {
    case pm25
    case pm10
    case no2
    case o3
    case so2

    var symbol: String {
        switch self {
        case .pm25: "PM2.5"
        case .pm10: "PM10"
        case .no2: "NO₂"
        case .o3: "O₃"
        case .so2: "SO₂"
        }
    }

    var name: String {
        switch self {
        case .pm25: "Fine particles"
        case .pm10: "Inhalable particles"
        case .no2: "Nitrogen dioxide"
        case .o3: "Ozone"
        case .so2: "Sulfur dioxide"
        }
    }
}

/// Air quality at one place from `/v1/air-quality`: the index now, measured
/// at a station close by or taken from FMI's SILAM model, and the model's
/// hourly forecast with the worst hour of each day.
nonisolated struct AirQualityResponse: Decodable, Sendable {
    /// Hourly mean concentrations in µg/m³; nil where not measured.
    nonisolated struct Pollutants: Decodable, Sendable {
        var pm25: Double?
        var pm10: Double?
        var no2: Double?
        var o3: Double?
        var so2: Double?

        func value(_ pollutant: AirPollutant) -> Double? {
            switch pollutant {
            case .pm25: pm25
            case .pm10: pm10
            case .no2: no2
            case .o3: o3
            case .so2: so2
            }
        }

        var measured: [AirPollutant] {
            AirPollutant.allCases.filter { value($0) != nil }
        }
    }

    nonisolated enum Source: String, Decodable, Sendable {
        case station
        case model
    }

    nonisolated struct Station: Decodable, Sendable {
        let fmisid: Int
        let name: String
        let distanceKm: Double

        enum CodingKeys: String, CodingKey {
            case fmisid, name
            case distanceKm = "distance_km"
        }
    }

    nonisolated struct Current: Decodable, Sendable {
        let source: Source
        let index: Int
        let level: AirQualityLevel
        let dominant: AirPollutant?
        let observedAt: Date
        let station: Station?
        let pollutants: Pollutants

        enum CodingKeys: String, CodingKey {
            case source, index, level, dominant, station, pollutants
            case observedAt = "observed_at"
        }
    }

    nonisolated struct Hour: Decodable, Sendable, Identifiable {
        let time: Date
        let index: Int
        let level: AirQualityLevel
        let dominant: AirPollutant?
        let pollutants: Pollutants

        var id: Date { time }

        enum CodingKeys: String, CodingKey {
            case time, index, level, dominant
        }

        init(time: Date, index: Int, level: AirQualityLevel, dominant: AirPollutant?, pollutants: Pollutants) {
            self.time = time
            self.index = index
            self.level = level
            self.dominant = dominant
            self.pollutants = pollutants
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            time = try container.decode(Date.self, forKey: .time)
            index = try container.decode(Int.self, forKey: .index)
            level = try container.decode(AirQualityLevel.self, forKey: .level)
            dominant = try container.decodeIfPresent(AirPollutant.self, forKey: .dominant)
            pollutants = try Pollutants(from: decoder)
        }
    }

    nonisolated struct Day: Decodable, Sendable, Identifiable {
        let date: String
        let index: Int
        let level: AirQualityLevel
        let dominant: AirPollutant?

        var id: String { date }
    }

    let timezone: String
    let current: Current
    let forecastFetchedAt: Date?
    let hourly: [Hour]
    let days: [Day]

    enum CodingKeys: String, CodingKey {
        case timezone, current, hourly, days
        case forecastFetchedAt = "forecast_fetched_at"
    }
}

enum AirQualityText {
    private static let outlookHours = 24

    /// "Measured at Helsinki Kallio 2." or that the value is modeled.
    static func source(_ current: AirQualityResponse.Current) -> String {
        if let station = current.station {
            return "Measured at \(station.name)."
        }
        return "Modeled for this area."
    }

    /// The range of the forecast index over the coming day; nil without a
    /// forecast.
    static func outlook(_ hourly: [AirQualityResponse.Hour]) -> String? {
        let levels = hourly.prefix(outlookHours).map(\.level)
        guard let best = levels.min(), let worst = levels.max() else { return nil }
        if best == worst {
            return "\(worst.title) expected over the next 24 hours."
        }
        return "\(best.title) to \(worst.title.lowercased()) expected over the next 24 hours."
    }

    static func summary(_ airQuality: AirQualityResponse) -> String {
        [source(airQuality.current), outlook(airQuality.hourly)].compactMap { $0 }.joined(separator: " ")
    }

    static func indexText(_ index: Int) -> String {
        "\(index) of 5"
    }

    static func concentration(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US")))) µg/m³"
    }

    static func distance(_ km: Double) -> String {
        if km < 1 {
            return "\(Int((km * 1000).rounded())) m"
        }
        return "\(km.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_US")))) km"
    }

    static func dayLabel(_ day: AirQualityResponse.Day, timeZone: TimeZone, now: Date = Date()) -> String {
        if day.date == APIDay.string(now, in: timeZone) { return "Today" }
        guard let date = APIDay.date(day.date, in: timeZone) else { return day.date }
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

extension AirQualityResponse {
    static func preview(now: Date = Date(), measured: Bool = true) -> AirQualityResponse {
        let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let hours: [Hour] = (0..<106).map { offset in
            let ozone = 58 + 8 * sin(Double(offset) / 9)
            let dust: Double = (30...36).contains(offset) ? 70 : 6
            let level: AirQualityLevel = dust > 50 ? .fair : (ozone > 60 ? .satisfactory : .good)
            return Hour(
                time: start.addingTimeInterval(Double(offset) * 3600),
                index: level.rank,
                level: level,
                dominant: dust > 50 ? .pm10 : .o3,
                pollutants: Pollutants(pm25: 2.1, pm10: dust, no2: 4.3, o3: ozone, so2: 0.5)
            )
        }
        let timeZone = TimeZone(identifier: "Europe/Helsinki")!
        let days: [Day] = (0..<5).map { offset in
            let level: AirQualityLevel = offset == 1 ? .fair : .satisfactory
            return Day(
                date: APIDay.string(now.addingTimeInterval(Double(offset) * 86400), in: timeZone),
                index: level.rank,
                level: level,
                dominant: offset == 1 ? .pm10 : .o3
            )
        }
        return AirQualityResponse(
            timezone: "Europe/Helsinki",
            current: Current(
                source: measured ? .station : .model,
                index: 2,
                level: .satisfactory,
                dominant: .o3,
                observedAt: start,
                station: measured ? Station(fmisid: 100662, name: "Helsinki Kallio 2", distanceKm: 1.4) : nil,
                pollutants: Pollutants(pm25: 3.0, pm10: 5.8, no2: 7.4, o3: 61.1, so2: measured ? 0.5 : nil)
            ),
            forecastFetchedAt: now,
            hourly: hours,
            days: days
        )
    }
}

/// The SILAM model's air quality index over Finland for one hour. A grid
/// value's whole part is the index level and its fraction how far the worst
/// pollutant has come toward the next level.
nonisolated struct AirQualityMapResponse: Decodable, Equatable {
    let dataTime: Date
    let forecastRun: Date
    let grid: TemperatureGrid?
    let stations: [AirQualityMapStation]

    enum CodingKeys: String, CodingKey {
        case dataTime = "data_time"
        case forecastRun = "forecast_run"
        case grid
        case stations
    }
}

/// A station's measured index at the map's hour.
nonisolated struct AirQualityMapStation: Decodable, Equatable, Identifiable {
    let fmisid: Int
    let name: String
    let lat: Double
    let lon: Double
    let level: AirQualityLevel
    let observedAt: Date

    var id: Int { fmisid }

    enum CodingKeys: String, CodingKey {
        case fmisid
        case name
        case lat
        case lon
        case level
        case observedAt = "observed_at"
    }
}
