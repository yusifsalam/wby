import Foundation

/// Today's measured visibility so far, one value per hour, from the nearest
/// station that measures it.
nonisolated struct ObservedVisibility: Codable {
    struct Point: Codable {
        let time: Date
        let visibility: Double
    }

    let station: StationInfo
    let hourly: [Point]
}

/// How far one can see, in the classes the visibility card and sheet name.
enum VisibilityLevel {
    case perfectlyClear
    case clear
    case good
    case moderate
    case poor
    case veryPoor

    init(meters: Double) {
        switch meters {
        case 30_000...: self = .perfectlyClear
        case 10_000...: self = .clear
        case 4_000...: self = .good
        case 2_000...: self = .moderate
        case 1_000...: self = .poor
        default: self = .veryPoor
        }
    }

    var label: String {
        switch self {
        case .perfectlyClear: "Perfectly clear"
        case .clear: "Clear"
        case .good: "Good"
        case .moderate: "Moderate"
        case .poor: "Poor"
        case .veryPoor: "Very poor"
        }
    }

    /// The card's one-line description, e.g. "Clear view."
    var sentence: String {
        switch self {
        case .perfectlyClear, .clear: "\(label) view."
        default: "\(label) visibility."
        }
    }

    var isLimited: Bool {
        switch self {
        case .poor, .veryPoor: true
        default: false
        }
    }
}

/// Visibility in meters as the app shows it: whole kilometers from 10 km,
/// one decimal from 1 km, whole meters below that.
enum VisibilityFormat {
    static func value(_ meters: Double) -> String {
        let km = meters / 1000
        if km >= 10 { return "\(Int(km.rounded()))" }
        if km >= 1 { return String(format: "%.1f", km) }
        return "\(Int(meters.rounded()))"
    }

    static func unit(_ meters: Double) -> String {
        meters < 1000 ? "m" : "km"
    }

    static func text(_ meters: Double) -> String {
        "\(value(meters)) \(unit(meters))"
    }

    /// A low–high span in one unit, e.g. "15–35" (km) or "300–800" (m).
    static func range(_ low: Double, _ high: Double) -> (value: String, unit: String) {
        if high < 1000 {
            return ("\(value(low))–\(value(high))", "m")
        }
        let lowText = low < 1000 ? String(format: "%.1f", low / 1000) : value(low)
        return ("\(lowText)–\(value(high))", "km")
    }
}
