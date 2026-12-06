import Foundation
import SwiftUI
import WidgetKit

@Observable
final class FavoritesStore {
    nonisolated static let watchContextKey = "favorites"

    private let persistenceEnabled: Bool
    private(set) var favorites: [FavoriteLocation] = []

    init(
        initialFavorites: [FavoriteLocation] = [],
        persistenceEnabled: Bool = true
    ) {
        self.persistenceEnabled = persistenceEnabled
        favorites = initialFavorites
        if persistenceEnabled {
            Self.migrateFromDocuments()
            load()
        }
    }

    @discardableResult
    func add(_ location: FavoriteLocation) -> FavoriteLocation {
        if let existing = favorites.first(where: {
            $0.latitude == location.latitude && $0.longitude == location.longitude
        }) {
            return existing
        }
        favorites.append(location)
        save()
        return location
    }

    func remove(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func replaceAll(_ locations: [FavoriteLocation]) {
        guard locations != favorites else { return }
        favorites = locations
        save()
    }

    nonisolated static func savedFavorites() -> [FavoriteLocation] {
        guard let data = try? Data(contentsOf: storeURL) else { return [] }
        return (try? JSONDecoder().decode([FavoriteLocation].self, from: data)) ?? []
    }

    private nonisolated static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("favorites.json")
    }

    private nonisolated static var storeURL: URL {
        if let container = AppGroup.containerURL {
            return container.appendingPathComponent("favorites.json")
        }
        return documentsURL
    }

    private var storeURL: URL { Self.storeURL }

    private static func migrateFromDocuments() {
        let source = documentsURL
        let destination = storeURL
        let fileManager = FileManager.default
        guard source != destination,
              fileManager.fileExists(atPath: source.path),
              !fileManager.fileExists(atPath: destination.path)
        else { return }
        try? fileManager.moveItem(at: source, to: destination)
    }

    private func save() {
        guard persistenceEnabled else { return }
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        try? data.write(to: storeURL, options: .atomic)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func load() {
        guard persistenceEnabled else { return }
        guard let data = try? Data(contentsOf: storeURL) else { return }
        do {
            favorites = try JSONDecoder().decode([FavoriteLocation].self, from: data)
        } catch {
            let backupURL = storeURL.deletingLastPathComponent().appendingPathComponent("favorites.unreadable.json")
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.moveItem(at: storeURL, to: backupURL)
        }
    }
}
