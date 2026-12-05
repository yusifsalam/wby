import WidgetKit

struct WeatherTimelineProvider: AppIntentTimelineProvider {
    private static let refreshInterval: TimeInterval = 30 * 60
    private static let retryInterval: TimeInterval = 15 * 60
    private static let hourlyEntryCount = 6

    func placeholder(in context: Context) -> WeatherEntry {
        .sample
    }

    func snapshot(for configuration: SelectLocationIntent, in context: Context) async -> WeatherEntry {
        if context.isPreview { return .sample }
        return await loadEntry(for: configuration)
    }

    func timeline(for configuration: SelectLocationIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await loadEntry(for: configuration)
        guard let weather = entry.weather else {
            return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(Self.retryInterval)))
        }
        let hourStarts = weather.hourlyForecast.map(\.time).filter { $0 > entry.date }.prefix(Self.hourlyEntryCount)
        return Timeline(
            entries: [entry] + hourStarts.map(entry.at),
            policy: .after(entry.date.addingTimeInterval(Self.refreshInterval))
        )
    }

    private func loadEntry(for configuration: SelectLocationIntent) async -> WeatherEntry {
        await WeatherEntryLoader.load(configuration.location ?? .currentLocation)
    }
}
