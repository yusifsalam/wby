import CoreLocation
import Foundation

/// Sunrise, sunset and civil twilight from NOAA's sunrise equation, plus the
/// sun's elevation at any instant.
enum Sun {
    struct Day {
        enum Polar {
            case midnightSun
            case polarNight
        }

        let start: Date
        let end: Date
        let sunrise: Date?
        let sunset: Date?
        let firstLight: Date?
        let lastLight: Date?
        let polar: Polar?

        var daylight: TimeInterval {
            if let sunrise, let sunset { return sunset.timeIntervalSince(sunrise) }
            return polar == .midnightSun ? end.timeIntervalSince(start) : 0
        }
    }

    struct MonthAverage: Identifiable {
        let month: Int
        /// Wall-clock minutes after local midnight.
        let sunrise: Double?
        let sunset: Double?
        let polar: Day.Polar?

        var id: Int { month }
    }

    struct Year {
        let months: [MonthAverage]
        let longest: Day
        let shortest: Day
        let midnightSun: ClosedRange<Date>?
        let polarNight: ClosedRange<Date>?
    }

    static func day(
        containing date: Date,
        coordinate: CLLocationCoordinate2D,
        timeZone: TimeZone,
        elevationMeters: Double = 0
    ) -> Day {
        let calendar = calendar(timeZone)
        return day(start: calendar.startOfDay(for: date), calendar: calendar, coordinate: coordinate, elevationMeters: elevationMeters)
    }

    static func isNight(coordinate: CLLocationCoordinate2D, date: Date, timeZone: TimeZone, elevationMeters: Double) -> Bool {
        let day = day(containing: date, coordinate: coordinate, timeZone: timeZone, elevationMeters: elevationMeters)
        guard let sunrise = day.sunrise, let sunset = day.sunset else { return false }
        return date < sunrise || date > sunset
    }

    /// Geometric elevation of the sun's center in degrees.
    static func elevation(at date: Date, coordinate: CLLocationCoordinate2D) -> Double {
        let d = timestampToJulianDay(date.timeIntervalSince1970) - j2000JulianDay
        let meanAnomaly = deg2rad(normalizeDegrees(357.5291 + 0.98560028 * d))
        let center = 1.9148 * sin(meanAnomaly) + 0.02 * sin(2 * meanAnomaly) + 0.0003 * sin(3 * meanAnomaly)
        let eclipticLongitude = deg2rad(normalizeDegrees(rad2deg(meanAnomaly) + center + 180.0 + 102.9372))
        let obliquity = deg2rad(23.4397)
        let declination = asin(sin(eclipticLongitude) * sin(obliquity))
        let rightAscension = atan2(sin(eclipticLongitude) * cos(obliquity), cos(eclipticLongitude))
        let siderealTime = deg2rad(normalizeDegrees(280.46061837 + 360.98564736629 * d))
        let hourAngle = siderealTime + deg2rad(coordinate.longitude) - rightAscension
        let latitude = deg2rad(coordinate.latitude)
        let sinElevation = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)
        return rad2deg(asin(max(-1, min(1, sinElevation))))
    }

    /// Monthly averages and the daylight extremes of the calendar year
    /// containing `date`.
    static func year(
        containing date: Date,
        coordinate: CLLocationCoordinate2D,
        timeZone: TimeZone,
        elevationMeters: Double = 0
    ) -> Year {
        let calendar = calendar(timeZone)
        let year = calendar.component(.year, from: date)
        func solve(_ start: Date) -> Day {
            day(start: start, calendar: calendar, coordinate: coordinate, elevationMeters: elevationMeters)
        }

        var days: [Day] = []
        var cursor = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? calendar.startOfDay(for: date)
        while calendar.component(.year, from: cursor) == year {
            days.append(solve(cursor))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        func wallMinutes(_ instant: Date) -> Double {
            let parts = calendar.dateComponents([.hour, .minute], from: instant)
            return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }

        let byMonth = Dictionary(grouping: days) { calendar.component(.month, from: $0.start) }
        let months = (1...12).map { month -> MonthAverage in
            let inMonth = byMonth[month] ?? []
            let timed = inMonth.compactMap { day -> (Double, Double)? in
                guard let sunrise = day.sunrise, let sunset = day.sunset else { return nil }
                let rise = wallMinutes(sunrise)
                var set = wallMinutes(sunset)
                if !calendar.isDate(sunset, inSameDayAs: day.start) { set += 24 * 60 }
                return (rise, set)
            }
            guard !timed.isEmpty else {
                return MonthAverage(month: month, sunrise: nil, sunset: nil, polar: inMonth.first?.polar)
            }
            let count = Double(timed.count)
            return MonthAverage(
                month: month,
                sunrise: timed.map(\.0).reduce(0, +) / count,
                sunset: timed.map(\.1).reduce(0, +) / count,
                polar: nil
            )
        }

        func run(around month: Int, of polar: Day.Polar) -> ClosedRange<Date>? {
            guard let center = calendar.date(from: DateComponents(year: year, month: month, day: 21)),
                  solve(center).polar == polar else { return nil }
            func edge(_ step: Int) -> Date {
                var edge = center
                for _ in 0..<200 {
                    guard let next = calendar.date(byAdding: .day, value: step, to: edge),
                          solve(next).polar == polar else { break }
                    edge = next
                }
                return edge
            }
            return edge(-1)...edge(1)
        }

        let fallback = solve(calendar.startOfDay(for: date))
        return Year(
            months: months,
            longest: days.max { $0.daylight < $1.daylight } ?? fallback,
            shortest: days.min { $0.daylight < $1.daylight } ?? fallback,
            midnightSun: run(around: 6, of: .midnightSun),
            polarNight: run(around: 12, of: .polarNight)
        )
    }

    // MARK: - NOAA sunrise equation

    private enum Crossing {
        case times(Date, Date)
        case alwaysAbove
        case alwaysBelow
    }

    private static func day(
        start: Date,
        calendar: Calendar,
        coordinate: CLLocationCoordinate2D,
        elevationMeters: Double
    ) -> Day {
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let noon = calendar.date(byAdding: .hour, value: 12, to: start) ?? start.addingTimeInterval(43200)
        let elevationDip = 2.076 * sqrt(max(elevationMeters, 0)) / 60.0
        let horizon = crossing(
            altitude: -(sunriseRefractionDegrees + elevationDip),
            noon: noon,
            coordinate: coordinate
        )
        let twilight = crossing(altitude: -civilTwilightDegrees, noon: noon, coordinate: coordinate)

        var sunrise: Date?
        var sunset: Date?
        var polar: Day.Polar?
        switch horizon {
        case .times(let rise, let set): (sunrise, sunset) = (rise, set)
        case .alwaysAbove: polar = .midnightSun
        case .alwaysBelow: polar = .polarNight
        }
        var firstLight: Date?
        var lastLight: Date?
        if case .times(let first, let last) = twilight {
            (firstLight, lastLight) = (first, last)
        }
        return Day(
            start: start,
            end: end,
            sunrise: sunrise,
            sunset: sunset,
            firstLight: firstLight,
            lastLight: lastLight,
            polar: polar
        )
    }

    private static func crossing(altitude: Double, noon: Date, coordinate: CLLocationCoordinate2D) -> Crossing {
        let jDate = timestampToJulianDay(noon.timeIntervalSince1970)

        // East-longitude positive, matching CLLocationCoordinate2D.
        let n = ceil(jDate - (j2000JulianDay + 0.0009) + leapSecondCorrectionDays)
        let jStar = n + 0.0009 - coordinate.longitude / 360.0

        let meanAnomaly = deg2rad(normalizeDegrees(357.5291 + 0.98560028 * jStar))
        let center = 1.9148 * sin(meanAnomaly)
            + 0.02 * sin(2 * meanAnomaly)
            + 0.0003 * sin(3 * meanAnomaly)
        let eclipticLongitude = deg2rad(normalizeDegrees(rad2deg(meanAnomaly) + center + 180.0 + 102.9372))

        let jTransit = j2000JulianDay
            + jStar
            + 0.0053 * sin(meanAnomaly)
            - 0.0069 * sin(2 * eclipticLongitude)

        let latitudeRad = deg2rad(coordinate.latitude)
        let sinDeclination = sin(eclipticLongitude) * sin(deg2rad(23.4397))
        let cosDeclination = cos(asin(sinDeclination))

        let cosHourAngle = (
            sin(deg2rad(altitude)) - sin(latitudeRad) * sinDeclination
        ) / (cos(latitudeRad) * cosDeclination)

        if cosHourAngle < -1 { return .alwaysAbove }
        if cosHourAngle > 1 { return .alwaysBelow }
        let hourAngle = acos(cosHourAngle)

        let riseJD = jTransit - hourAngle / (2.0 * .pi)
        let setJD = jTransit + hourAngle / (2.0 * .pi)
        return .times(
            roundedToNearestMinute(Date(timeIntervalSince1970: julianDayToTimestamp(riseJD))),
            roundedToNearestMinute(Date(timeIntervalSince1970: julianDayToTimestamp(setJD)))
        )
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func roundedToNearestMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60.0).rounded() * 60.0)
    }

    private static func timestampToJulianDay(_ timestamp: Double) -> Double {
        timestamp / 86400.0 + unixEpochJulianDay
    }

    private static func julianDayToTimestamp(_ julianDay: Double) -> Double {
        (julianDay - unixEpochJulianDay) * 86400.0
    }

    private static let unixEpochJulianDay = 2440587.5
    private static let j2000JulianDay = 2451545.0
    private static let leapSecondCorrectionDays = 69.184 / 86400.0
    private static let sunriseRefractionDegrees = 0.833
    private static let civilTwilightDegrees = 6.0
    private static func deg2rad(_ value: Double) -> Double { value * .pi / 180.0 }
    private static func rad2deg(_ value: Double) -> Double { value * 180.0 / .pi }

    private static func normalizeDegrees(_ value: Double) -> Double {
        let normalized = value.truncatingRemainder(dividingBy: 360.0)
        return normalized < 0 ? normalized + 360.0 : normalized
    }
}

enum SunFormat {
    static func time(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = timeFormatter
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// "9.05" from wall-clock minutes after midnight.
    static func clock(minutes: Double) -> String {
        let total = Int(minutes.rounded()) % (24 * 60)
        return "\(total / 60).\(String(format: "%02d", total % 60))"
    }

    /// "6 hr 33 min", "45 min", "24 hr".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        if rest == 0 { return "\(hours) hr" }
        return "\(hours) hr \(rest) min"
    }

    /// "June 21".
    static func monthDay(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = monthDayFormatter
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMMM d"
        return f
    }()
}
