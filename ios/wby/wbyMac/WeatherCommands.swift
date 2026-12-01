import SwiftUI

struct WeatherCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Refresh") { model.refreshRequest += 1 }
                .keyboardShortcut("r")
            Button("Weather Map") { model.pager.showingMap = true }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Leaderboard") { model.showingLeaderboard = true }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Divider()
        }

        CommandMenu("Location") {
            Button("Previous Location") { model.selectAdjacent(-1) }
                .keyboardShortcut("[")
            Button("Next Location") { model.selectAdjacent(1) }
                .keyboardShortcut("]")
            Divider()
            ForEach(model.pages.prefix(9).enumerated(), id: \.element.id) { index, page in
                Toggle(model.name(for: page.location), isOn: Binding(
                    get: { model.selection == page.id },
                    set: { if $0 { model.selection = page.id } }
                ))
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
            }
            if case .favorite(let id) = model.selection {
                Divider()
                Button("Remove from Favorites") { model.removeFavorite(id: id) }
            }
        }
    }
}
