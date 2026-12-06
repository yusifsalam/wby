import SwiftUI

struct WatchRootView: View {
    let locationService: LocationService
    let weatherStore: WeatherStore
    let favoritesStore: FavoritesStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = WeatherPageLink.currentLocationID

    private struct Page: Identifiable {
        let id: String
        let location: WeatherLocation
    }

    private var pages: [Page] {
        [Page(id: WeatherPageLink.currentLocationID, location: .gps)] + favoritesStore.favorites.map {
            Page(id: $0.id.uuidString, location: .favorite($0))
        }
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(pages) { page in
                Tab(value: page.id) {
                    WatchWeatherPage(
                        location: page.location,
                        locationService: locationService,
                        weatherStore: weatherStore
                    )
                }
            }
        }
        .tabViewStyle(.page)
        .onOpenURL { url in
            guard let id = WeatherPageLink.locationID(from: url) else { return }
            selection = pages.contains { $0.id == id } ? id : WeatherPageLink.currentLocationID
        }
        .onChange(of: pages.map(\.id)) { _, ids in
            if !ids.contains(selection) {
                selection = WeatherPageLink.currentLocationID
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await locationService.requestFreshLocation() }
        }
    }
}

#Preview {
    WatchRootView(
        locationService: LocationService(),
        weatherStore: WeatherStore(seed: [(FavoriteLocation.previewHelsinki.coordinate, WeatherEntry.sample.weather!)]),
        favoritesStore: FavoritesStore(initialFavorites: [.previewHelsinki], persistenceEnabled: false)
    )
}
