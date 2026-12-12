import SwiftUI

/// What falls in an hour, as the precipitation chart colors it.
enum PrecipitationKind: CaseIterable {
    case rain
    case sleet
    case snow

    var label: String {
        switch self {
        case .rain: "Rain"
        case .sleet: "Sleet"
        case .snow: "Snow"
        }
    }

    var color: Color {
        switch self {
        case .rain: .cyan
        case .sleet: Color(red: 0.62, green: 0.78, blue: 0.95)
        case .snow: .white
        }
    }

    /// From the hour's SmartSymbol, or its temperature when the symbol shows
    /// no precipitation.
    static func of(_ hour: HourlyForecast) -> PrecipitationKind {
        switch SmartSymbol.normalizedCode(from: hour.symbol) {
        case (41...49)?: return .sleet
        case (51...59)?: return .snow
        case (11...39)?, (61...79)?: return .rain
        default: return (hour.temperature ?? 1) <= 0 ? .snow : .rain
        }
    }
}

/// Hourly precipitation rate classes (AMS: light up to 2.5 mm/h, moderate
/// up to 7.6 mm/h) on a chart axis where each class takes a third.
enum PrecipitationIntensity {
    struct Band {
        let label: String
        let lower: Double
        let upper: Double
    }

    static let bands = [
        Band(label: "Light", lower: 0, upper: 2.5),
        Band(label: "Moderate", lower: 2.5, upper: 7.6),
        Band(label: "Heavy", lower: 7.6, upper: 20),
    ]

    static func label(for mmPerHour: Double) -> String {
        (bands.first { mmPerHour < $0.upper } ?? bands[bands.count - 1]).label
    }

    /// 0–1 height on the chart; the light class grows with the square root.
    static func fraction(_ mmPerHour: Double) -> Double {
        let value = max(mmPerHour, 0)
        let index = bands.firstIndex { value < $0.upper } ?? bands.count - 1
        let band = bands[index]
        var within = min((value - band.lower) / (band.upper - band.lower), 1)
        if index == 0 { within = within.squareRoot() }
        return (Double(index) + within) / Double(bands.count)
    }

    /// "1", "0.4": whole millimeters without a decimal.
    static func amountText(_ mm: Double) -> String {
        if abs(mm.rounded() - mm) < 0.05 {
            return "\(Int(mm.rounded()))"
        }
        return String(format: "%.1f", mm)
    }

    /// Fresh snow depth in whole centimeters from liquid water, at 10–15 cm
    /// per cm of water: "4–6", "1", "<1" ("under 1" in prose).
    static func snowDepthText(_ mm: Double, prose: Bool = false) -> String {
        let low = Int(mm.rounded())
        let high = Int((mm * 1.5).rounded())
        if low == 0 { return prose ? "under 1" : "<1" }
        return low == high ? "\(low)" : "\(low)–\(high)"
    }
}
