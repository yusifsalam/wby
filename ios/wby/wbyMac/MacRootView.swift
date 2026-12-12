import SwiftUI

struct MacRootView: View {
    let model: AppModel

    @State private var windowFrame = CGRect(x: 0, y: 0, width: 1100, height: 820)
    @State private var popoverBounds = DetailPopoverBounds()

    private var windowSize: CGSize { windowFrame.size }

    var body: some View {
        NavigationSplitView {
            LocationSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 360)
        } detail: {
            if let page = model.selectedPage {
                WeatherDetailColumn(model: model, page: page)
            } else {
                ContentUnavailableView(
                    "No Location Selected",
                    systemImage: "location.slash",
                    description: Text("Choose a place in the sidebar.")
                )
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .environment(\.detailPopoverBounds, popoverBounds)
        .onChange(of: model.favoritesStore.favorites) {
            let ids = Set(model.pages.map(\.id))
            model.pager.backgrounds = model.pager.backgrounds.filter { ids.contains($0.key) }
            model.pager.offsets = model.pager.offsets.filter { ids.contains($0.key) }
            if let selection = model.selection, !ids.contains(selection) {
                model.selection = .gps
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            windowFrame = $0
            popoverBounds.rect = $0
        }
        .onOpenURL { model.open($0) }
        .sheet(isPresented: Bindable(model.pager).showingMap) {
            MacWeatherMapSheet(
                model: model,
                size: CGSize(
                    width: max(640, windowSize.width - 120),
                    height: max(480, windowSize.height - 100)
                )
            )
        }
        .sheet(isPresented: Bindable(model).showingLeaderboard) {
            LeaderboardView(
                locationService: model.locationService,
                weatherService: model.weatherStore.service
            )
            .scrollIndicators(.never)
            .frame(
                width: max(560, min(760, windowSize.width - 120)),
                height: max(480, windowSize.height - 100)
            )
        }
    }
}
