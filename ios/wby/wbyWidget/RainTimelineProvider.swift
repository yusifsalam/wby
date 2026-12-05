import WidgetKit

struct RainTimelineProvider: AppIntentTimelineProvider {
    private static let wetRefreshInterval: TimeInterval = 15 * 60
    private static let dryRefreshInterval: TimeInterval = 30 * 60
    private static let retryInterval: TimeInterval = 15 * 60
    private static let entryStep: TimeInterval = 5 * 60
    private static let entrySpan: TimeInterval = 45 * 60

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
            return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(Self.retryInterval)))
        }
        let refresh = entry.isWetWithinHour ? Self.wetRefreshInterval : Self.dryRefreshInterval
        let lastEntry = nowcast.origin.addingTimeInterval(Self.entrySpan)
        let later = stride(from: Self.entryStep, through: Self.entrySpan, by: Self.entryStep)
            .map { entry.date.addingTimeInterval($0) }
            .filter { $0 <= lastEntry }
        return Timeline(
            entries: [entry] + later.map(entry.at),
            policy: .after(entry.date.addingTimeInterval(refresh))
        )
    }

    private func loadEntry(for configuration: SelectLocationIntent) async -> RainEntry {
        let weatherEntry = await WeatherEntryLoader.load(configuration.location ?? .currentLocation)
        guard let place = weatherEntry.place else {
            return RainEntry(weatherEntry: weatherEntry, nowcast: nil)
        }
        let nowcast = try? await WeatherService().fetchPrecipitationNowcast(lat: place.latitude, lon: place.longitude)
        return RainEntry(weatherEntry: weatherEntry, nowcast: nowcast)
    }
}
