import SwiftUI

struct MacRootView: View {
    @Bindable var model: AppModel

    @Environment(\.openWindow) private var openWindow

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
        .onChange(of: model.favoritesStore.favorites) {
            let ids = Set(model.pages.map(\.id))
            model.pager.backgrounds = model.pager.backgrounds.filter { ids.contains($0.key) }
            model.pager.offsets = model.pager.offsets.filter { ids.contains($0.key) }
            if let selection = model.selection, !ids.contains(selection) {
                model.selection = .gps
            }
        }
        .onChange(of: model.pager.showingMap) { _, showing in
            guard showing else { return }
            model.pager.showingMap = false
            openWindow(id: WindowID.map)
        }
    }
}
