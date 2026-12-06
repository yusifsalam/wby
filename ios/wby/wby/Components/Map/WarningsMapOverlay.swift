import MapKit
#if os(macOS)
import AppKit
private typealias OverlayColor = NSColor
#else
import UIKit
private typealias OverlayColor = UIColor
#endif

/// The warned areas of one severity as a map overlay. The severity travels
/// in the overlay's title, where the map delegate reads it back.
enum WarningsMapOverlay {
    /// One overlay per severity for the areas of `warnings`, least severe
    /// first so the worse colors draw on top. An area several warnings share
    /// is drawn once per severity.
    static func overlays(for warnings: [MapWarning]) -> [MKMultiPolygon] {
        WarningSeverity.allCases.compactMap { severity in
            var seen = Set<[Double]>()
            var polygons: [MKPolygon] = []
            for warning in warnings where warning.warning.severity == severity {
                for area in warning.areas {
                    for ring in area.polygons where seen.insert(ring).inserted {
                        polygons.append(polygon(ring))
                    }
                }
            }
            guard !polygons.isEmpty else { return nil }
            let overlay = MKMultiPolygon(polygons)
            overlay.title = severity.rawValue
            return overlay
        }
    }

    static func isWarningOverlay(_ overlay: MKOverlay) -> Bool {
        severity(of: overlay) != nil
    }

    static func renderer(for overlay: MKOverlay) -> MKOverlayRenderer? {
        guard let polygons = overlay as? MKMultiPolygon, let severity = severity(of: overlay) else { return nil }
        let renderer = MKMultiPolygonRenderer(multiPolygon: polygons)
        let color = color(severity)
        renderer.fillColor = color.withAlphaComponent(0.35)
        renderer.strokeColor = color.withAlphaComponent(0.9)
        renderer.lineWidth = 1
        return renderer
    }

    private static func severity(of overlay: MKOverlay) -> WarningSeverity? {
        guard let polygons = overlay as? MKMultiPolygon, let title = polygons.title else { return nil }
        return WarningSeverity(rawValue: title)
    }

    private static func polygon(_ ring: [Double]) -> MKPolygon {
        var coordinates: [CLLocationCoordinate2D] = []
        coordinates.reserveCapacity(ring.count / 2)
        var index = 0
        while index + 1 < ring.count {
            coordinates.append(CLLocationCoordinate2D(latitude: ring[index], longitude: ring[index + 1]))
            index += 2
        }
        return MKPolygon(coordinates: coordinates, count: coordinates.count)
    }

    private static func color(_ severity: WarningSeverity) -> OverlayColor {
        switch severity {
        case .yellow: .systemYellow
        case .orange: .systemOrange
        case .red: .systemRed
        }
    }
}
