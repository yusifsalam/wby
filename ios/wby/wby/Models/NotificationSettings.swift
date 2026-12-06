import Foundation

/// What one place notifies about.
nonisolated struct PlaceNotificationSettings: Codable, Equatable, Sendable {
    var warnings = false
    var warningSeverity: WarningSeverity = .yellow
    var marineWarnings = false
    var rainStarting = false
    var rainStopping = false
    var aurora = false
    var auroraLevel: AuroraLevel = .medium
    var dailySummary = false
    /// Minutes after midnight, Finnish time.
    var summaryMinute = 7 * 60

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        warnings = try values.decodeIfPresent(Bool.self, forKey: .warnings) ?? false
        warningSeverity = try values.decodeIfPresent(WarningSeverity.self, forKey: .warningSeverity) ?? .yellow
        marineWarnings = try values.decodeIfPresent(Bool.self, forKey: .marineWarnings) ?? false
        rainStarting = try values.decodeIfPresent(Bool.self, forKey: .rainStarting) ?? false
        rainStopping = try values.decodeIfPresent(Bool.self, forKey: .rainStopping) ?? false
        aurora = try values.decodeIfPresent(Bool.self, forKey: .aurora) ?? false
        auroraLevel = try values.decodeIfPresent(AuroraLevel.self, forKey: .auroraLevel) ?? .medium
        dailySummary = try values.decodeIfPresent(Bool.self, forKey: .dailySummary) ?? false
        summaryMinute = try values.decodeIfPresent(Int.self, forKey: .summaryMinute) ?? 7 * 60
    }

    var isEnabled: Bool {
        warnings || rainStarting || rainStopping || aurora || dailySummary
    }

    private static let finland = TimeZone(identifier: "Europe/Helsinki") ?? .current

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = finland
        return calendar
    }

    /// `summaryMinute` as a time today in Finland, for a time picker.
    var summaryTime: Date {
        get {
            let calendar = Self.calendar
            let start = calendar.startOfDay(for: Date())
            return calendar.date(bySettingHour: summaryMinute / 60, minute: summaryMinute % 60, second: 0, of: start) ?? start
        }
        set {
            let parts = Self.calendar.dateComponents([.hour, .minute], from: newValue)
            summaryMinute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    /// The time zone `summaryTime` is in.
    static var summaryTimeZone: TimeZone { finland }

    /// The kinds switched on, for a one-line summary.
    var enabledKinds: [String] {
        var kinds: [String] = []
        if warnings { kinds.append("Warnings") }
        if rainStarting || rainStopping { kinds.append("Rain") }
        if aurora { kinds.append("Aurora") }
        if dailySummary { kinds.append("Summary") }
        return kinds
    }
}

/// A place notifications can be set up for: the current location or a
/// favorite. `id` is the one `WeatherPageLink` uses.
nonisolated struct NotificationPlace: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let latitude: Double?
    let longitude: Double?

    var isCurrentLocation: Bool {
        id == WeatherPageLink.currentLocationID
    }

    static func currentLocation(_ shared: SharedLocation?) -> NotificationPlace {
        NotificationPlace(
            id: WeatherPageLink.currentLocationID,
            name: shared?.placeName ?? "My Location",
            latitude: shared?.latitude,
            longitude: shared?.longitude
        )
    }

    init(id: String, name: String, latitude: Double?, longitude: Double?) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ favorite: FavoriteLocation) {
        self.init(
            id: favorite.id.uuidString,
            name: favorite.name,
            latitude: favorite.latitude,
            longitude: favorite.longitude
        )
    }
}

extension AuroraLevel {
    /// The chances a place can ask to be notified from.
    nonisolated static let notifiable: [AuroraLevel] = allCases.filter { $0 != .none }
}
