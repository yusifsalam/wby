import AppIntents
import Foundation

nonisolated struct WidgetLocationEntity: AppEntity {
    static let currentLocation = WidgetLocationEntity(
        id: WeatherPageLink.currentLocationID,
        name: "Current Location"
    )

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Location" }
    static var defaultQuery: WidgetLocationQuery { WidgetLocationQuery() }

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    var isCurrentLocation: Bool { id == WeatherPageLink.currentLocationID }

    static func removed(id: String) -> WidgetLocationEntity {
        WidgetLocationEntity(id: id, name: "Removed Location")
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(favorite: FavoriteLocation) {
        self.init(id: favorite.id.uuidString, name: favorite.name)
    }
}

nonisolated struct WidgetLocationQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetLocationEntity] {
        let all = Self.allEntities()
        return identifiers.map { id in all.first { $0.id == id } ?? .removed(id: id) }
    }

    func suggestedEntities() async throws -> [WidgetLocationEntity] {
        Self.allEntities()
    }

    func defaultResult() async -> WidgetLocationEntity? {
        .currentLocation
    }

    private static func allEntities() -> [WidgetLocationEntity] {
        [.currentLocation] + FavoritesStore.savedFavorites().map(WidgetLocationEntity.init(favorite:))
    }
}
