import WidgetKit

struct WeatherTimelineProvider: AppIntentTimelineProvider {
    private static let refreshInterval: TimeInterval = 30 * 60
    private static let hourlyEntryCount = 6

    func placeholder(in context: Context) -> WeatherEntry {
        .sample
    }

    func snapshot(for configuration: SelectLocationIntent, in context: Context) async -> WeatherEntry {
        if context.isPreview { return .sample }
        return await loadEntry(for: configuration, in: context)
    }

    func timeline(for configuration: SelectLocationIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await loadEntry(for: configuration, in: context)
        guard let weather = entry.weather else {
            let retry = (entry.problem ?? .weatherUnavailable).retryInterval
            return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(retry)))
        }
        if let nowcast = entry.nowcast {
            let isWet = RainEntry(weatherEntry: entry, nowcast: nowcast).isWetWithinHour
            return Timeline(
                entries: [entry] + NowcastTimeline.laterDates(after: entry.date, nowcast: nowcast).map(entry.at),
                policy: .after(NowcastTimeline.refreshDate(after: entry.date, isWet: isWet))
            )
        }
        let hourStarts = weather.hourlyForecast.map(\.time).filter { $0 > entry.date }.prefix(Self.hourlyEntryCount)
        return Timeline(
            entries: [entry] + hourStarts.map(entry.at),
            policy: .after(entry.date.addingTimeInterval(Self.refreshInterval))
        )
    }

    #if os(watchOS)
    func recommendations() -> [AppIntentRecommendation<SelectLocationIntent>] {
        []
    }
    #endif

    private func loadEntry(for configuration: SelectLocationIntent, in context: Context) async -> WeatherEntry {
        var entry = await WeatherEntryLoader.load(configuration.location ?? .currentLocation)
        #if !os(watchOS)
        if context.family == .systemExtraLarge {
            entry.nowcast = await WeatherEntryLoader.nowcast(for: entry)
        }
        #endif
        return entry
    }
}
