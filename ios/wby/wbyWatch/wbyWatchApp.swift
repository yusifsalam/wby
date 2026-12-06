import SwiftUI

@main
struct wbyWatchApp: App {
    @State private var locationService: LocationService
    @State private var weatherStore: WeatherStore
    @State private var favoritesStore: FavoritesStore
    @State private var favoritesReceiver: WatchFavoritesReceiver

    init() {
        let favoritesStore = FavoritesStore()
        _locationService = State(initialValue: LocationService())
        _weatherStore = State(initialValue: WeatherStore())
        _favoritesStore = State(initialValue: favoritesStore)
        _favoritesReceiver = State(initialValue: WatchFavoritesReceiver(store: favoritesStore))
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView(
                locationService: locationService,
                weatherStore: weatherStore,
                favoritesStore: favoritesStore
            )
        }
    }
}
