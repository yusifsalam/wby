@preconcurrency import CoreLocation
import MapKit

@MainActor
final class WidgetLocationFetcher: NSObject, CLLocationManagerDelegate {
    private static let recentFixAge: TimeInterval = 15 * 60

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    var isAuthorized: Bool { manager.isAuthorizedForWidgetUpdates }

    func currentLocation(timeout: Duration = .seconds(5)) async -> CLLocation? {
        guard manager.isAuthorizedForWidgetUpdates else { return nil }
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
