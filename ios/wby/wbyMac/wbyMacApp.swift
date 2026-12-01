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
}
