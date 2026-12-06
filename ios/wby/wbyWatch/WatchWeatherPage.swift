import CoreLocation
import SwiftUI

struct WatchWeatherPage: View {
    let location: WeatherLocation
    let locationService: LocationService
    let weatherStore: WeatherStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var nowcast: PrecipitationNowcast?
    @State private var aurora: AuroraResponse?
    @State private var warnings: WarningsResponse?
    @State private var airQuality: AirQualityResponse?
    @State private var extrasKey: WeatherStore.Key?
    @State private var errorMessage: String?
    @State private var attempt = 0

    private struct LoadKey: Equatable {
        let place: WeatherStore.Key?
        let isActive: Bool
        let attempt: Int
    }

    private var coordinate: CLLocationCoordinate2D? {
        switch location {
        case .gps: locationService.coordinate
        case .favorite(let favorite): favorite.coordinate
        }
    }

    private var locationID: String {
        switch location {
        case .gps: WeatherPageLink.currentLocationID
        case .favorite(let favorite): favorite.id.uuidString
        }
    }

    private var placeName: String? {
        switch location {
        case .gps: locationService.placeName
        case .favorite(let favorite): favorite.name
        }
    }

    private var stored: WeatherStore.Entry? {
        coordinate.flatMap { weatherStore.entry(for: $0) }
    }

    private var entry: WeatherEntry? {
        guard let coordinate, let stored else { return nil }
        return WeatherEntry(
            date: Date(),
            locationID: locationID,
            place: WidgetPlace(name: placeName, latitude: coordinate.latitude, longitude: coordinate.longitude),
            weather: stored.weather,
            isSavedCopy: stored.isSavedCopy
        )
    }

    var body: some View {
        let entry = entry
        NavigationStack {
            content(entry)
                .navigationTitle(entry?.locationName ?? placeName ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .containerBackground(for: .navigation) {
                    WatchBackground(scene: entry?.scene)
                }
        }
        .task(id: LoadKey(place: coordinate.map(WeatherStore.Key.init), isActive: scenePhase == .active, attempt: attempt)) {
            guard scenePhase == .active else { return }
            await load()
        }
    }

    @ViewBuilder
    private func content(_ entry: WeatherEntry?) -> some View {
        if let entry, let weather = entry.weather {
            ScrollView {
                VStack(spacing: 8) {
                    WatchNowSection(entry: entry)
                    if let current = warnings?.current(at: entry.date), !current.isEmpty {
                        WatchWarningsSection(warnings: current, timeZone: weather.resolvedTimeZone, now: entry.date)
                    }
                    if let summary = rainSummary(entry) {
                        WatchRainSection(summary: summary)
                    }
                    WatchHourlySection(entry: entry)
                    WatchDailySection(entry: entry)
                    if let airQuality {
                        WatchAirQualitySection(airQuality: airQuality)
                    }
                    if let aurora, aurora.hasDarkness {
                        WatchAuroraSection(aurora: aurora, timeZone: weather.resolvedTimeZone)
                    }
                }
                .padding(.horizontal, 4)
            }
        } else if coordinate == nil {
            locationMessage
        } else if let errorMessage {
            WatchMessageView(
                symbolName: "icloud.slash",
                title: "Weather unavailable",
                message: errorMessage,
                retry: { attempt += 1 }
            )
        } else {
            ProgressView()
        }
    }

    @ViewBuilder
    private var locationMessage: some View {
        if locationService.isDenied {
            WatchMessageView(
                symbolName: "location.slash",
                title: "Location is off",
                message: "Allow location for wby in Settings, or add places on iPhone."
            )
        } else if locationService.lastFixFailed {
            WatchMessageView(
                symbolName: "location.slash",
                title: "Location not found",
                message: "Couldn't get your location.",
                retry: { Task { await locationService.requestFreshLocation() } }
            )
        } else {
            ProgressView()
        }
    }

    private func rainSummary(_ entry: WeatherEntry) -> NowcastSummary? {
        guard let nowcast, nowcast.coverage else { return nil }
        return RainEntry(weatherEntry: entry, nowcast: nowcast).summary
    }

    private func load() async {
        guard let coordinate else { return }
        let key = WeatherStore.Key(coordinate)
        let samePlace = extrasKey == key
        let service = weatherStore.service
        let (lat, lon) = (coordinate.latitude, coordinate.longitude)
        async let rain = Self.refreshed(nowcast, keepOnFailure: samePlace) {
            try await service.fetchPrecipitationNowcast(lat: lat, lon: lon)
        }
        async let lights = Self.refreshed(aurora, keepOnFailure: samePlace) {
            try await service.fetchAurora(lat: lat, lon: lon)
        }
        async let alerts = Self.refreshed(warnings, keepOnFailure: samePlace) {
            try await service.fetchWarnings(lat: lat, lon: lon)
        }
        async let air = Self.refreshed(airQuality, keepOnFailure: samePlace, emptyStatuses: [404, 503]) {
            try await service.fetchAirQuality(lat: lat, lon: lon)
        }
        do {
            try await weatherStore.load(coordinate)
            errorMessage = nil
        } catch {
            if (error as? WeatherError)?.isCancellation != true, !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }
        let (newNowcast, newAurora, newWarnings, newAirQuality) = await (rain, lights, alerts, air)
        guard !Task.isCancelled else { return }
        nowcast = newNowcast
        aurora = newAurora
        warnings = newWarnings
        airQuality = newAirQuality
        extrasKey = key
    }

    /// The fetched value; nil when the server has nothing for the place. A
    /// failed request returns `current` when `keepOnFailure` is set.
    private static func refreshed<Value: Sendable>(
        _ current: Value?,
        keepOnFailure: Bool,
        emptyStatuses: Set<Int> = [404],
        _ fetch: @Sendable () async throws -> Value
    ) async -> Value? {
        do {
            return try await fetch()
        } catch WeatherError.httpStatus(let status, _) where emptyStatuses.contains(status) {
            return nil
        } catch {
            return keepOnFailure ? current : nil
        }
    }
}

#Preview {
    TabView {
        WatchWeatherPage(
            location: .favorite(.previewHelsinki),
            locationService: LocationService(),
            weatherStore: WeatherStore(seed: [(FavoriteLocation.previewHelsinki.coordinate, WeatherEntry.sample.weather!)])
        )
    }
}
