import SwiftUI

@main
struct wbyMacApp: App {
    @State private var model = AppModel()
    @AppStorage("showsMenuBarExtra") private var showsMenuBarExtra = true

    var body: some Scene {
        Window("Weather", id: WindowID.main) {
            MacRootView(model: model)
                .scrollIndicators(.never)
        }
        .defaultSize(width: 1440, height: 920)
        .commands {
            WeatherCommands(model: model)
        }

        Window("Weather Map", id: WindowID.map) {
            MacWeatherMapWindow(model: model)
        }
        .defaultSize(width: 1100, height: 820)
        .keyboardShortcut("m", modifiers: [.command, .shift])

        Window("Leaderboard", id: WindowID.leaderboard) {
            LeaderboardView(
                locationService: model.locationService,
                weatherService: model.weatherStore.service
            )
            .frame(minWidth: 420, minHeight: 520)
            .scrollIndicators(.never)
        }
        .defaultSize(width: 520, height: 760)
        .keyboardShortcut("l", modifiers: [.command, .shift])

        Settings {
            SettingsView()
                .formStyle(.grouped)
                .frame(width: 520)
                .fixedSize(horizontal: false, vertical: true)
        }

        MenuBarExtra(isInserted: $showsMenuBarExtra) {
            MenuBarWeatherView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "main"
    static let map = "map"
    static let leaderboard = "leaderboard"
}
