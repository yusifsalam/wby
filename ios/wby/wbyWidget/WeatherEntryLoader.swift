import CoreLocation
import Foundation

enum WeatherEntryLoader {
    static func load(_ location: WidgetLocationEntity) async -> WeatherEntry {
        let place: WidgetPlace
        switch await resolvePlace(location) {
        case .success(let resolved):
            place = resolved
        case .failure(let problem):
            return WeatherEntry(date: Date(), locationID: location.id, place: nil, weather: nil, problem: problem)
        }
        do {
            let service = WeatherService()
            #if os(watchOS)
            let warnings: [WeatherWarning] = []
            #else
            async let fetchedWarnings = try? service.fetchWarnings(lat: place.latitude, lon: place.longitude)
            #endif
            let load = try await service.loadWeather(lat: place.latitude, lon: place.longitude, reload: false)
            let now = Date()
            if load.isSavedCopy, !load.weather.hourlyForecast.contains(where: { $0.time > now }) {
                throw WidgetProblem.weatherUnavailable
            }
            #if !os(watchOS)
            let warnings = await fetchedWarnings?.warnings ?? []
            #endif
            return WeatherEntry(
                date: now,
                locationID: location.id,
                place: place,
                weather: load.weather,
                isSavedCopy: load.isSavedCopy,
                warnings: warnings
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

    static func nowcast(for entry: WeatherEntry) async -> PrecipitationNowcast? {
        guard let place = entry.place else { return nil }
        return try? await WeatherService().fetchPrecipitationNowcast(lat: place.latitude, lon: place.longitude)
    }

    private static func resolvePlace(_ location: WidgetLocationEntity) async -> Result<WidgetPlace, WidgetProblem> {
        guard location.isCurrentLocation else {
            guard let favorite = FavoritesStore.savedFavorites().first(where: { $0.id.uuidString == location.id }) else {
                return .failure(.locationRemoved)
            }
            return .success(WidgetPlace(name: favorite.name, latitude: favorite.latitude, longitude: favorite.longitude))
        }
        let cached = SharedLocationCache.load()
        let fetcher = WidgetLocationFetcher()
        let lastAppFix = cached.flatMap { $0.isRecent() ? $0.location : nil }
        guard let fix = await fetcher.currentLocation() ?? lastAppFix else {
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
