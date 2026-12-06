@preconcurrency import CoreLocation
import MapKit

@MainActor
final class WidgetLocationFetcher: NSObject, CLLocationManagerDelegate {
    private static let recentFixAge: TimeInterval = 15 * 60

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    func currentLocation(timeout: Duration = .seconds(5)) async -> CLLocation? {
        guard isAuthorized else { return nil }
        if let recent = manager.location, -recent.timestamp.timeIntervalSinceNow < Self.recentFixAge {
            return recent
        }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
            Task {
                try? await Task.sleep(for: timeout)
                self.finish(nil)
            }
        }
    }

    private var isAuthorized: Bool {
        #if os(watchOS)
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: true
        default: false
        }
        #else
        manager.isAuthorizedForWidgetUpdates
        #endif
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }

    static func placeName(for location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        return try? await request.mapItems.first?.areaName
    }
}
