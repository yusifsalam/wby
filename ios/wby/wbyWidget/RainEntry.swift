import WidgetKit

struct RainEntry: TimelineEntry {
    let weatherEntry: WeatherEntry
    let nowcast: PrecipitationNowcast?

    var date: Date { weatherEntry.date }

    var problem: WidgetProblem? {
        switch weatherEntry.problem {
        case .locationUnavailable, .locationRemoved: weatherEntry.problem
        default: nowcast == nil ? .radarUnavailable : nil
        }
    }

    var kind: PrecipitationKind {
        .from(symbolCode: weatherEntry.currentHour?.symbol, temperature: weatherEntry.temperature)
    }

    var summary: NowcastSummary? {
        nowcast.map { NowcastSummary(nowcast: $0, at: date, kind: kind) }
    }

    var isWetWithinHour: Bool {
        nowcast?.steps.contains { ($0.rate ?? 0) >= NowcastSummary.wetThreshold } ?? false
    }

    func at(_ date: Date) -> RainEntry {
        RainEntry(weatherEntry: weatherEntry.at(date), nowcast: nowcast)
    }
}

extension RainEntry {
    static let sample = RainEntry(weatherEntry: .sample, nowcast: WeatherEntry.sample.nowcast)
}
