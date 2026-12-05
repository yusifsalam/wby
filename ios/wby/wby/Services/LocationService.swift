@preconcurrency import CoreLocation
import MapKit
#if os(iOS)
import WidgetKit
#endif

@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    // CLLocationManager delivers a stream of near-identical fixes at
    // kilometer accuracy. CLLocationCoordinate2D isn't Equatable, so the
    // @Observable setter can't skip redundant writes — back it with an
    // Equatable struct so identical fixes don't invalidate observing views.
    private struct Coordinate: Equatable {
        var latitude: Double
        var longitude: Double
    }

    private var storedCoordinate: Coordinate?

    var coordinate: CLLocationCoordinate2D? {
        get {
            storedCoordinate.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
        }
        set {
            storedCoordinate = newValue.map {
                Coordinate(latitude: $0.latitude, longitude: $0.longitude)
            }
        }
    }
    var altitudeMeters: Double?
    var placeName: String?
    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var lastFixFailed = false
    private(set) var isAuthorizationKnown = false

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: true
        default: false
        }
    }

    private var pendingContinuations: [CheckedContinuation<CLLocationCoordinate2D?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        authorizationStatus = manager.authorizationStatus
    }

    func requestAuthorizationIfNeeded() {
        guard manager.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    /// One-shot location request. If authorized, suspends until CLLocationManager delivers a fix.
    /// If not yet authorized, triggers the permission prompt and returns the last known coordinate.
    func requestFreshLocation() async -> CLLocationCoordinate2D? {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            return coordinate
        case .authorizedWhenInUse, .authorizedAlways:
            return await withCheckedContinuation { continuation in
                pendingContinuations.append(continuation)
                manager.requestLocation()
            }
        default:
            return coordinate
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        isAuthorizationKnown = true
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastFixFailed = false
        coordinate = location.coordinate
        altitudeMeters = Self.validAltitude(from: location)
        shareLocation(location.coordinate, placeName: nil)
        reverseGeocode(location)
        let waiting = pendingContinuations
        pendingContinuations.removeAll()
        for c in waiting { c.resume(returning: location.coordinate) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastFixFailed = true
        let waiting = pendingContinuations
        pendingContinuations.removeAll()
        for c in waiting { c.resume(returning: nil) }
    }

    private func reverseGeocode(_ location: CLLocation) {
        guard let request = MKReverseGeocodingRequest(location: location) else { return }
        request.getMapItems { [weak self] items, _ in
            guard let mapItem = items?.first else { return }
            let name = mapItem.areaName
            Task { @MainActor in
                self?.placeName = name
                self?.shareLocation(location.coordinate, placeName: name)
            }
        }
    }

    private func shareLocation(_ coordinate: CLLocationCoordinate2D, placeName: String?) {
        #if os(iOS)
        let changed = SharedLocationCache.save(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            placeName: placeName
        )
        if changed {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    private static func validAltitude(from location: CLLocation) -> Double? {
        guard location.verticalAccuracy >= 0 else { return nil }
        let altitude = location.altitude
        guard altitude.isFinite else { return nil }
        return altitude
    }
}
