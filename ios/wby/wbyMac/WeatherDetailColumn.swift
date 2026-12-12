import SwiftUI

struct WeatherDetailColumn: View {
    let model: AppModel
    let page: LocationPage

    @AppStorage("dynamicEffectsEnabled") private var dynamicEffectsEnabled = true
    @State private var sheetPresented = false

    var body: some View {
        ZStack {
            RootBackgroundView(
                dynamicEffectsEnabled: dynamicEffectsEnabled,
                isCovered: sheetPresented || model.showingLeaderboard,
                currentPageID: page.id,
                pager: model.pager
            )
            .backgroundExtensionEffect()
            .ignoresSafeArea(edges: .top)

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
        .scrollEdgeEffectHidden(true, for: .top)
        .navigationTitle(model.name(for: page.location))
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    model.refreshRequest += 1
                }
                .help("Refresh (⌘R)")
                Button("Weather Map", systemImage: "map") {
                    model.pager.showingMap = true
                }
                .help("Weather Map (⇧⌘M)")
                Button("Leaderboard", systemImage: "chart.bar.fill") {
                    model.showingLeaderboard = true
                }
                .help("Leaderboard (⇧⌘L)")
            }
        }
    }
}
