import WidgetKit

struct RainEntry: TimelineEntry {
    let weatherEntry: WeatherEntry
    private let fetchedNowcast: PrecipitationNowcast?

    init(weatherEntry: WeatherEntry, nowcast: PrecipitationNowcast?) {
        self.weatherEntry = weatherEntry
        fetchedNowcast = nowcast
    }

    var date: Date { weatherEntry.date }

    var nowcast: PrecipitationNowcast? {
        guard let fetchedNowcast, !fetchedNowcast.isExpired(at: date) else { return nil }
        return fetchedNowcast
    }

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

    var relevance: TimelineEntryRelevance? {
        guard problem == nil, let steps = nowcast?.steps else { return TimelineEntryRelevance(score: 0) }
        let current = steps.map(\.time).filter { $0 <= date }.max() ?? date
        let peak = steps.filter { $0.time >= current }.compactMap(\.rate).max() ?? 0
        guard peak >= NowcastSummary.wetThreshold else { return TimelineEntryRelevance(score: 0) }
        return TimelineEntryRelevance(score: Float(10 + 90 * NowcastSummary.level(peak)))
    }

    func at(_ date: Date) -> RainEntry {
        RainEntry(weatherEntry: weatherEntry.at(date), nowcast: fetchedNowcast)
    }
}

extension RainEntry {
    static let sample = RainEntry(weatherEntry: .sample, nowcast: WeatherEntry.sample.nowcast)
}
