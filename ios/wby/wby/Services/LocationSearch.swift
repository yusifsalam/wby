import CoreLocation
import Foundation
import MapKit
import Observation

enum LocationSearch {
    enum Failure: LocalizedError {
        case lookupFailed
        case outsideFinland

        var errorDescription: String? {
            switch self {
            case .lookupFailed: "Couldn't look up that place. Try again."
            case .outsideFinland: "Weather is only available for places in Finland."
            }
        }
    }

    static func favorite(for completion: MKLocalSearchCompletion) async throws -> FavoriteLocation {
        let request = MKLocalSearch.Request(completion: completion)
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first,
              let favorite = favoriteLocation(from: item)
        else {
            throw Failure.lookupFailed
        }
        if let region = item.addressRepresentations?.region, region != .finland {
            throw Failure.outsideFinland
        }
        return favorite
    }

    private static func favoriteLocation(from item: MKMapItem) -> FavoriteLocation? {
        let coordinate = item.location.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        return FavoriteLocation(
            id: UUID(),
            name: item.favoriteDisplayName ?? "Unknown",
            subtitle: item.favoriteSubtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }
}

struct LocationSearchResult: Identifiable {
    let id: String
    let completion: MKLocalSearchCompletion
}

@Observable
final class LocationSearchCompleter: NSObject, MKLocalSearchCompleterDelegate {
    var results: [LocationSearchResult] = []

    private let completer: MKLocalSearchCompleter = {
        let c = MKLocalSearchCompleter()
        c.resultTypes = [.address, .pointOfInterest]
        c.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 64.9, longitude: 25.5),
            span: MKCoordinateSpan(latitudeDelta: 11.0, longitudeDelta: 13.0)
        )
        return c
    }()

    override init() {
        super.init()
        completer.delegate = self
    }

    func update(query: String) {
        if query.count < 2 {
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    private static let finlandNames: [String] = {
        var names = ["Finland", "Suomi"]
        for locale in [Locale.current] + Locale.preferredLanguages.map(Locale.init(identifier:)) {
            if let name = locale.localizedString(forRegionCode: "FI"), !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }()

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        var seen = Set<String>()
        results = completer.results.compactMap { completion in
            let sub = completion.subtitle
            guard Self.finlandNames.contains(where: sub.contains) else { return nil }
            let id = "\(completion.title)\n\(sub)"
            guard seen.insert(id).inserted else { return nil }
            return LocationSearchResult(id: id, completion: completion)
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        results = []
    }
}
