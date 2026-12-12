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

    /// The warnings of `warnings` with an area drawn over `coordinate`, most
    /// severe first.
    static func warnings(_ warnings: [MapWarning], at coordinate: CLLocationCoordinate2D) -> [MapWarning] {
        warnings
            .filter { warning in
                warning.areas.contains { area in
                    area.polygons.contains { ring($0, contains: coordinate) }
                }
            }
            .sorted { $0.warning.severity > $1.warning.severity }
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

    private static func ring(_ ring: [Double], contains coordinate: CLLocationCoordinate2D) -> Bool {
        let count = ring.count / 2
        guard count >= 3 else { return false }
        let lat = coordinate.latitude
        let lon = coordinate.longitude
        var inside = false
        var j = count - 1
        for i in 0..<count {
            let latI = ring[2 * i], lonI = ring[2 * i + 1]
            let latJ = ring[2 * j], lonJ = ring[2 * j + 1]
            if (latI > lat) != (latJ > lat),
               lon < (lonJ - lonI) * (lat - latI) / (latJ - latI) + lonI
            {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    private static func color(_ severity: WarningSeverity) -> OverlayColor {
        switch severity {
        case .yellow: .systemYellow
        case .orange: .systemOrange
        case .red: .systemRed
        }
    }
}
