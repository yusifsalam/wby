import CoreLocation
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
        let location = configuration.location ?? .currentLocation
        let place: WidgetPlace
        switch await resolvePlace(location) {
        case .success(let resolved):
            place = resolved
        case .failure(let problem):
            return WeatherEntry(date: Date(), locationID: location.id, place: nil, weather: nil, problem: problem)
        }
        do {
            let load = try await WeatherService().loadWeather(lat: place.latitude, lon: place.longitude, reload: false)
            return WeatherEntry(
                date: Date(),
                locationID: location.id,
                place: place,
                weather: load.weather,
                isSavedCopy: load.isSavedCopy
            )
        } catch {
            return WeatherEntry(
                date: Date(),
                locationID: location.id,
                place: place,
                weather: nil,
                problem: .weatherUnavailable
            )
        }
    }

    private func resolvePlace(_ location: WidgetLocationEntity) async -> Result<WidgetPlace, WidgetProblem> {
        guard location.isCurrentLocation else {
            guard let favorite = FavoritesStore.savedFavorites().first(where: { $0.id.uuidString == location.id }) else {
                return .failure(.locationRemoved)
            }
            return .success(WidgetPlace(name: favorite.name, latitude: favorite.latitude, longitude: favorite.longitude))
        }
        let cached = SharedLocationCache.load()
        let fetcher = WidgetLocationFetcher()
        guard let fix = await fetcher.currentLocation() ?? cached?.location else {
            return .failure(.locationUnavailable)
        }
        var name = cached.flatMap { $0.isNear(fix) ? $0.placeName : nil }
        if name == nil {
            name = await WidgetLocationFetcher.placeName(for: fix)
        }
        return .success(WidgetPlace(
            name: name,
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude
        ))
    }
}
