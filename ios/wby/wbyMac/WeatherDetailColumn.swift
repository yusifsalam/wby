import SwiftUI

struct WeatherDetailColumn: View {
    let model: AppModel
    let page: LocationPage

    @AppStorage("dynamicEffectsEnabled") private var dynamicEffectsEnabled = true
    @Environment(\.openWindow) private var openWindow
    @State private var sheetPresented = false

    var body: some View {
        ZStack {
            RootBackgroundView(
                dynamicEffectsEnabled: dynamicEffectsEnabled,
                isCovered: sheetPresented,
                currentPageID: page.id,
                pager: model.pager
            )
            .backgroundExtensionEffect()

            WeatherPageView(
                location: page.location,
                pageID: page.id,
                pager: model.pager,
                locationService: model.locationService,
                weatherStore: model.weatherStore
            )
            .id(page.id)
            .onPreferenceChange(BackgroundCoveredKey.self) { sheetPresented = $0 }
        }
        .environment(\.weatherRefreshRequest, model.refreshRequest)
        .navigationTitle(model.name(for: page.location))
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    model.refreshRequest += 1
                }
                .help("Refresh (⌘R)")
                Button("Weather Map", systemImage: "map") {
                    openWindow(id: WindowID.map)
                }
                .help("Weather Map (⇧⌘M)")
                Button("Leaderboard", systemImage: "chart.bar.fill") {
                    openWindow(id: WindowID.leaderboard)
                }
                .help("Leaderboard (⇧⌘L)")
            }
        }
    }
}
