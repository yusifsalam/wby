import Foundation
import MapKit

nonisolated final class FavoritePinAnnotation: NSObject, MKAnnotation {
    let id: UUID
    let title: String?
    let coordinate: CLLocationCoordinate2D
    var weather: FavoritePinWeather?
    var isVisibleAtCurrentZoom: Bool = true

    init(id: UUID, title: String, coordinate: CLLocationCoordinate2D, weather: FavoritePinWeather?) {
        self.id = id
        self.title = title
        self.coordinate = coordinate
        self.weather = weather
        super.init()
    }
}

final class PreviewPinAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var placeName: String?
    var weather: PreviewWeather?
    var loadState: PreviewLoadState

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
        placeName = nil
        weather = nil
        loadState = .loading
        super.init()
    }
}

/// An air quality station on the air quality layer, with its measured index
/// at the selected hour.
final class AirQualityStationAnnotation: NSObject, MKAnnotation {
    let fmisid: Int
    let coordinate: CLLocationCoordinate2D
    let title: String?
    @objc dynamic var subtitle: String?
    var level: AirQualityLevel

    init(station: AirQualityMapStation) {
        fmisid = station.fmisid
        coordinate = CLLocationCoordinate2D(latitude: station.lat, longitude: station.lon)
        title = station.name
        level = station.level
        super.init()
        subtitle = Self.subtitle(for: station)
    }

    func update(from station: AirQualityMapStation) {
        level = station.level
        subtitle = Self.subtitle(for: station)
    }

    private static func subtitle(for station: AirQualityMapStation) -> String {
        "\(station.level.title), \(station.observedAt.formatted(date: .omitted, time: .shortened))"
    }
}

func formatFallbackPlaceName(_ coordinate: CLLocationCoordinate2D) -> String {
    String(format: "%.2f, %.2f", locale: Locale(identifier: "en_US_POSIX"), coordinate.latitude, coordinate.longitude)
}

extension MKMapView {
    var favoritePinAnnotations: [FavoritePinAnnotation] {
        annotations.compactMap { $0 as? FavoritePinAnnotation }
    }

    var airQualityStationAnnotations: [AirQualityStationAnnotation] {
        annotations.compactMap { $0 as? AirQualityStationAnnotation }
    }

    func favoritePinAnnotation(id: UUID) -> FavoritePinAnnotation? {
        favoritePinAnnotations.first { $0.id == id }
    }

    func bubbleView(for annotation: MKAnnotation) -> BubbleAnnotationView? {
        view(for: annotation) as? BubbleAnnotationView
    }
}
