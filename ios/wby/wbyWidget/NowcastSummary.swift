import Foundation

enum PrecipitationKind {
    case rain
    case sleet
    case snow

    static func from(symbolCode: String?, temperature: Double?) -> PrecipitationKind {
        if let code = symbolCode.flatMap(Int.init) {
            switch code % 100 {
            case 51...59: return .snow
            case 14, 17, 41...49: return .sleet
            case 11, 21...39, 61...77: return .rain
            default: break
            }
        }
        guard let temperature else { return .rain }
        return temperature <= 0 ? .snow : .rain
    }

    var noun: String {
        switch self {
        case .rain: "Rain"
        case .sleet: "Sleet"
        case .snow: "Snow"
        }
    }

    var symbolName: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .sleet: "cloud.sleet.fill"
        case .snow: "cloud.snow.fill"
        }
    }
}

struct NowcastSummary {
    static let wetThreshold = 0.1
    static let slotCount = 13
    private static let step: TimeInterval = 5 * 60
    private static let fullHorizon: TimeInterval = 45 * 60

    let title: String
    let short: String
    let symbolName: String
    let rates: [Double?]

    init(nowcast: PrecipitationNowcast, at date: Date, kind: PrecipitationKind) {
        let steps = nowcast.steps.sorted { $0.time < $1.time }
        rates = Self.slotRates(steps, from: date)

        let current = steps.last { $0.time <= date } ?? steps.first
        guard nowcast.coverage, let currentRate = current?.rate else {
            title = "No radar coverage here"
            short = "No radar coverage"
            symbolName = "antenna.radiowaves.left.and.right.slash"
            return
        }

        let future = steps.filter { $0.time > date && $0.time <= date.addingTimeInterval(3600) }
        let horizon = (steps.last?.time).map { $0.timeIntervalSince(date) } ?? 0
        let horizonMinutes = max(5, Int((horizon / 60 / 5).rounded(.down)) * 5)
        let noun = kind.noun
        let lower = noun.lowercased()

        if currentRate >= Self.wetThreshold {
            symbolName = kind.symbolName
            if let stop = future.first(where: { ($0.rate ?? 0) < Self.wetThreshold }) {
                let minutes = Self.minutes(from: date, to: stop.time)
                title = "\(noun) stopping in \(minutes) min"
                short = "\(noun) stops in \(minutes) min"
            } else {
                let peak = ([currentRate] + future.compactMap(\.rate)).max() ?? currentRate
                let intensity = Self.intensity(peak)
                title = horizon >= Self.fullHorizon
                    ? "\(intensity) \(lower) for the next hour"
                    : "\(intensity) \(lower) for the next \(horizonMinutes) min"
                short = "\(intensity) \(lower)"
            }
        } else if let start = future.first(where: { ($0.rate ?? 0) >= Self.wetThreshold }) {
            let minutes = Self.minutes(from: date, to: start.time)
            symbolName = kind.symbolName
            title = "\(noun) starting in \(minutes) min"
            short = "\(noun) in \(minutes) min"
        } else {
            symbolName = "umbrella"
            if horizon >= Self.fullHorizon {
                title = "No \(lower) in the next hour"
                short = "No \(lower) next hour"
            } else {
                title = "No \(lower) for \(horizonMinutes) min"
                short = "No \(lower) for \(horizonMinutes) min"
            }
        }
    }

    static func level(_ rate: Double) -> Double {
        min(1, log1p(4 * max(rate, 0)) / log1p(40))
    }

    private static func slotRates(_ steps: [PrecipitationNowcast.Step], from date: Date) -> [Double?] {
        guard let last = steps.last?.time else { return Array(repeating: nil, count: slotCount) }
        return (0..<slotCount).map { slot in
            let time = date.addingTimeInterval(Double(slot) * step)
            guard time < last.addingTimeInterval(step) else { return nil }
            return steps.last { $0.time <= time }?.rate ?? steps.first?.rate
        }
    }

    private static func minutes(from date: Date, to time: Date) -> Int {
        let raw = time.timeIntervalSince(date) / 60
        return max(5, Int((raw / 5).rounded()) * 5)
    }

    private static func intensity(_ rate: Double) -> String {
        switch rate {
        case ..<2.5: "Light"
        case ..<7.6: "Moderate"
        default: "Heavy"
        }
    }
}
