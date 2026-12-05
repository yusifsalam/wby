import CoreLocation
import Foundation
import Observation

struct LocationPage: Identifiable, Hashable {
    let id: WeatherPageID
    let location: WeatherLocation
}

@Observable
final class AppModel {
    let locationService = LocationService()
    let weatherStore = WeatherStore()
    let favoritesStore = FavoritesStore()
    let pager = WeatherPagerModel()

    var selection: WeatherPageID? {
        didSet { persistSelection() }
    }

    var refreshRequest = 0
    var showingLeaderboard = false

    private static let selectionKey = "selectedLocationID"
    private static let menuBarRefreshInterval: Duration = .seconds(10 * 60)

    init() {
        var restored = WeatherPageID.gps
        if let raw = UserDefaults.standard.string(forKey: Self.selectionKey),
           let id = UUID(uuidString: raw),
           favoritesStore.favorites.contains(where: { $0.id == id })
        {
            restored = .favorite(id)
        }
        selection = restored
    }

    var pages: [LocationPage] {
        [LocationPage(id: .gps, location: .gps)] + favoritesStore.favorites.map {
            LocationPage(id: .favorite($0.id), location: .favorite($0))
        }
    }

    var selectedPage: LocationPage? {
        pages.first { $0.id == selection }
    }

    func coordinate(for location: WeatherLocation) -> CLLocationCoordinate2D? {
        switch location {
        case .gps: locationService.coordinate
        case .favorite(let favorite): favorite.coordinate
        }
    }

    func name(for location: WeatherLocation) -> String {
        switch location {
        case .gps: locationService.placeName ?? "My Location"
        case .favorite(let favorite): favorite.name
        }
    }

    func weather(for location: WeatherLocation) -> WeatherResponse? {
        coordinate(for: location).flatMap { weatherStore.entry(for: $0)?.weather }
    }

    /// The place the menu bar follows: the current location when known,
    /// otherwise the first favorite.
    var menuBarLocation: WeatherLocation? {
        if locationService.coordinate != nil { return .gps }
        return favoritesStore.favorites.first.map(WeatherLocation.favorite)
    }

    func open(_ url: URL) {
        guard let pageID = WeatherPageID(url: url) else { return }
        selection = pages.contains { $0.id == pageID } ? pageID : .gps
    }

    func selectAdjacent(_ delta: Int, wraps: Bool = true) {
        let ids = pages.map(\.id)
        guard let current = selection.flatMap(ids.firstIndex(of:)) else {
            selection = ids.first
            return
        }
        let target = current + delta
        if wraps {
            selection = ids[(target + ids.count) % ids.count]
        } else if ids.indices.contains(target) {
            selection = ids[target]
        }
    }

    func addFavorite(_ favorite: FavoriteLocation) {
        let stored = favoritesStore.add(favorite)
        selection = .favorite(stored.id)
        Task { _ = try? await weatherStore.load(stored.coordinate) }
    }

    func removeFavorite(id: UUID) {
        guard let index = favoritesStore.favorites.firstIndex(where: { $0.id == id }) else { return }
        if selection == .favorite(id) {
            selection = .gps
        }
        favoritesStore.remove(at: IndexSet(integer: index))
    }

    func loadAllWeather() async {
        let coordinates = (locationService.coordinate.map { [$0] } ?? []) + favoritesStore.favorites.map(\.coordinate)
        await withTaskGroup(of: Void.self) { group in
            for coordinate in coordinates {
                group.addTask { _ = try? await self.weatherStore.load(coordinate) }
            }
        }
    }

    func keepMenuBarWeatherFresh() async {
        locationService.requestAuthorizationIfNeeded()
        while !Task.isCancelled {
            _ = await locationService.requestFreshLocation()
            if let location = menuBarLocation, let coordinate = coordinate(for: location) {
                _ = try? await weatherStore.load(coordinate)
            }
            try? await Task.sleep(for: Self.menuBarRefreshInterval)
        }
    }

    private func persistSelection() {
        switch selection {
        case .favorite(let id):
            UserDefaults.standard.set(id.uuidString, forKey: Self.selectionKey)
        case .gps, nil:
            UserDefaults.standard.removeObject(forKey: Self.selectionKey)
        }
    }
}
