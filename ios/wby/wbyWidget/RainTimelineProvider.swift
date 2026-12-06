import WidgetKit

struct RainTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RainEntry {
        .sample
    }

    func snapshot(for configuration: SelectLocationIntent, in context: Context) async -> RainEntry {
        if context.isPreview { return .sample }
        return await loadEntry(for: configuration)
    }

    func timeline(for configuration: SelectLocationIntent, in context: Context) async -> Timeline<RainEntry> {
        let entry = await loadEntry(for: configuration)
        guard let nowcast = entry.nowcast, entry.problem == nil else {
            let retry = (entry.problem ?? .radarUnavailable).retryInterval
            return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(retry)))
        }
        return Timeline(
            entries: [entry] + NowcastTimeline.laterDates(after: entry.date, nowcast: nowcast).map(entry.at),
            policy: .after(NowcastTimeline.refreshDate(after: entry.date, isWet: entry.isWetWithinHour))
        )
    }

    #if os(watchOS)
    func recommendations() -> [AppIntentRecommendation<SelectLocationIntent>] {
        []
    }
    #endif

    private func loadEntry(for configuration: SelectLocationIntent) async -> RainEntry {
        let weatherEntry = await WeatherEntryLoader.load(configuration.location ?? .currentLocation)
        return RainEntry(weatherEntry: weatherEntry, nowcast: await WeatherEntryLoader.nowcast(for: weatherEntry))
    }
}
