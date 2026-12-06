import CoreLocation
import WidgetKit

struct WidgetPlace {
    let name: String?
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum WidgetProblem: Error {
    case locationUnavailable
    case locationRemoved
    case weatherUnavailable
    case radarUnavailable

    var message: String {
        switch self {
        case .locationUnavailable: "Open wby to share your location"
        case .locationRemoved: "Location removed. Edit the widget to pick another."
        case .weatherUnavailable: "Weather unavailable"
        case .radarUnavailable: "Radar data unavailable"
        }
    }

    var shortMessage: String {
        switch self {
        case .locationUnavailable: "Location needed"
        case .locationRemoved: "Location removed"
        case .weatherUnavailable: "No weather data"
        case .radarUnavailable: "No radar data"
        }
    }

    var retryInterval: TimeInterval {
        switch self {
        case .locationRemoved: 60 * 60
        case .locationUnavailable, .weatherUnavailable, .radarUnavailable: 15 * 60
        }
    }

    var symbolName: String {
        switch self {
        case .locationUnavailable: "location.slash"
        case .locationRemoved: "mappin.slash"
        case .weatherUnavailable: "icloud.slash"
        case .radarUnavailable: "antenna.radiowaves.left.and.right.slash"
        }
    }
}

struct WeatherEntry: TimelineEntry {
    private static let observationValidFor: TimeInterval = 60 * 60

    let date: Date
    let locationID: String
    let place: WidgetPlace?
    let weather: WeatherResponse?
    var isSavedCopy = false
    var problem: WidgetProblem?
    var nowcast: PrecipitationNowcast?
    var warnings: [WeatherWarning] = []

    /// The warnings that have not expired by the entry's date, in the API's
    /// order: land warnings first, the most severe of each first.
    var currentWarnings: [WeatherWarning] {
        warnings.filter { $0.expires > date }
    }

    var topWarning: WeatherWarning? { currentWarnings.first }

    var relevance: TimelineEntryRelevance? {
        guard let worst = currentWarnings.filter({ $0.isInEffect(at: date) }).map(\.severity).max() else { return nil }
        return TimelineEntryRelevance(score: Float(10 + 30 * worst.rank))
    }

    var isCurrentLocation: Bool { locationID == WeatherPageLink.currentLocationID }
    var url: URL { WeatherPageLink.url(locationID: locationID) }

    var locationName: String {
        place?.name ?? weather?.station.name ?? (isCurrentLocation ? "My Location" : "—")
    }

    var timeZone: TimeZone {
        weather?.resolvedTimeZone ?? TimeZone(identifier: "Europe/Helsinki")!
    }

    var currentHour: HourlyForecast? {
        guard let hourly = weather?.hourlyForecast else { return nil }
        return hourly.last { $0.time <= date } ?? hourly.first
    }

    var temperature: Double? {
        if let current = weather?.current, let observed = current.resolvedTemperature,
           date.timeIntervalSince(current.observedAt) < Self.observationValidFor {
            return observed
        }
        return currentHour?.temperature ?? weather?.current.resolvedTemperature
    }

    var today: DailyForecast? { upcomingDays(1).first }

    func upcomingDays(_ count: Int) -> [DailyForecast] {
        guard let daily = weather?.dailyForecast else { return [] }
        let todayString = APIDay.string(date, in: timeZone)
        let upcoming = daily.filter { $0.date >= todayString }
        return Array((upcoming.isEmpty ? daily : upcoming).prefix(count))
    }

    func at(_ date: Date) -> WeatherEntry {
        WeatherEntry(
            date: date,
            locationID: locationID,
            place: place,
            weather: weather,
            isSavedCopy: isSavedCopy,
            problem: problem,
            nowcast: nowcast,
            warnings: warnings
        )
    }

    private var baseSymbolCode: String? {
        currentHour?.symbol ?? today?.symbol
    }

    var symbolCode: String? {
        guard let coordinate = place?.coordinate else { return baseSymbolCode }
        return WeatherSymbols.nightAdjusted(
            baseSymbolCode,
            coordinate: coordinate,
            at: date,
            timeZone: timeZone,
            elevationMeters: 0
        )
    }

    var symbolName: String { SmartSymbol.systemImageName(for: symbolCode) }

    var condition: String? { WeatherSymbols.conditionDescription(from: symbolCode) }

    var scene: WeatherScene { WeatherScene.from(symbolCode: symbolCode) }

    var highLowText: String? {
        guard let high = today?.high, let low = today?.low else { return nil }
        return "H:\(high.displayText())°  L:\(low.displayText())°"
    }

    var highLowSpokenText: String? {
        guard let high = today?.high, let low = today?.low else { return nil }
        return "High \(high.displayText())°, low \(low.displayText())°"
    }

    func symbolName(for hour: HourlyForecast) -> String {
        guard let coordinate = place?.coordinate else { return SmartSymbol.systemImageName(for: hour.symbol) }
        return SmartSymbol.systemImageName(for: WeatherSymbols.nightAdjusted(
            hour.symbol,
            coordinate: coordinate,
            at: hour.time,
            timeZone: timeZone,
            elevationMeters: 0
        ))
    }

    static func degrees(_ value: Double?) -> String {
        value.map { "\($0.displayText())°" } ?? "--"
    }

    func upcomingHours(_ count: Int) -> [HourlyForecast] {
        guard let hourly = weather?.hourlyForecast else { return [] }
        return Array(hourly.filter { $0.time > date }.prefix(count))
    }
}

extension WeatherEntry {
    static let sample: WeatherEntry = {
        let now = Date()
        let hourStart = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let symbols = ["2", "4", "4", "6", "7", "37", "38", "6", "4", "2", "1", "1"]
        let temperatures: [Double] = [-3, -2, -2, -1, -1, 0, 0, -1, -2, -3, -4, -4]
        let hourly = symbols.indices.map { index in
            HourlyForecast(
                time: hourStart.addingTimeInterval(Double(index) * 3600),
                temperature: temperatures[index],
                symbol: symbols[index]
            )
        }
        let days = ["2", "38", "57", "4", "1"]
        let highs: [Double] = [0, 2, -1, -4, -6]
        let lows: [Double] = [-5, -1, -6, -9, -12]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        let daily = days.indices.map { index in
            let day = calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: now)) ?? now
            return DailyForecast(
                date: APIDay.string(day, in: calendar.timeZone),
                high: highs[index],
                low: lows[index],
                symbol: days[index],
                windSpeedAvg: nil,
                precipitationMm: nil
            )
        }
        let weather = WeatherResponse(
            station: StationInfo(name: "Helsinki Kaisaniemi", distanceKm: 1.2),
            current: CurrentConditions(
                temperature: -3,
                feelsLike: -7,
                windSpeed: 3,
                windGust: 6,
                windDirection: 200,
                humidity: 88,
                pressure: 1012,
                observedAt: now
            ),
            hourlyForecast: hourly,
            dailyForecast: daily,
            timezone: "Europe/Helsinki"
        )
        let origin = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 300).rounded(.down) * 300)
        let rates: [Double] = [0, 0, 0, 0.2, 0.6, 1.4, 2.8, 4.1, 3.2, 1.8, 0.9, 0.4, 0.1, 0]
        let steps = rates.enumerated().map { index, rate in
            PrecipitationNowcast.Step(time: origin.addingTimeInterval(Double(index) * 300), rate: rate)
        }
        return WeatherEntry(
            date: now,
            locationID: WeatherPageLink.currentLocationID,
            place: WidgetPlace(name: "Helsinki", latitude: 60.1699, longitude: 24.9384),
            weather: weather,
            nowcast: PrecipitationNowcast(origin: origin, coverage: true, steps: steps)
        )
    }()
}
