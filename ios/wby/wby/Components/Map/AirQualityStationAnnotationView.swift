import MapKit
import SwiftUI

/// A dot in the color of the station's measured air quality level; selecting
/// it shows the station's name, level and hour.
final class AirQualityStationAnnotationView: MKAnnotationView {
    static let reuseID = "AirQualityStation"

    private static let diameter: CGFloat = 12

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = true
        collisionMode = .none
        displayPriority = .required
        frame = CGRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func configure(with annotation: AirQualityStationAnnotation) {
        self.annotation = annotation
        image = Self.dot(color: annotation.level.color)
        #if os(iOS)
        accessibilityLabel = annotation.title
        accessibilityValue = annotation.level.title
        #else
        setAccessibilityLabel(annotation.title)
        setAccessibilityValue(annotation.level.title)
        #endif
    }

    #if os(iOS)
    private static func dot(color: Color) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        return UIGraphicsImageRenderer(size: size).image { context in
            draw(in: context.cgContext, size: size, fill: UIColor(color).cgColor)
        }
    }
    #else
    private static func dot(color: Color) -> NSImage {
        let size = CGSize(width: diameter, height: diameter)
        return NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context, size: size, fill: NSColor(color).cgColor)
            return true
        }
    }
    #endif

    private static func draw(in context: CGContext, size: CGSize, fill: CGColor) {
        let border: CGFloat = 2
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: border / 2, dy: border / 2)
        context.setFillColor(fill)
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(border)
        context.addEllipse(in: rect)
        context.drawPath(using: .fillStroke)
    }
}
