import CoreGraphics
import MapKit
import SwiftUI

#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct RenderedImage {
    let cgImage: CGImage
    let scale: CGFloat

    var image: Image {
        Image(decorative: cgImage, scale: scale)
    }
}

/// Draws over an `MKMapSnapshotter` snapshot in a top-left-origin context
/// measured in points, on either platform.
struct MapSnapshotCanvas {
    let context: CGContext
    let size: CGSize
    private let snapshot: MKMapSnapshotter.Snapshot

    fileprivate init(context: CGContext, size: CGSize, snapshot: MKMapSnapshotter.Snapshot) {
        self.context = context
        self.size = size
        self.snapshot = snapshot
    }

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let point = snapshot.point(for: coordinate)
        #if os(iOS)
        return point
        #else
        return CGPoint(x: point.x, y: size.height - point.y)
        #endif
    }

    func draw(_ image: CGImage, in rect: CGRect) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    func drawDot(at center: CGPoint, diameter: CGFloat, fill: CGColor) {
        let rect = CGRect(
            x: center.x - diameter / 2,
            y: center.y - diameter / 2,
            width: diameter,
            height: diameter
        )
        context.setFillColor(fill)
        context.fillEllipse(in: rect)
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(3)
        context.strokeEllipse(in: rect)
    }
}

enum MapSnapshotCompositor {
    static func compose(
        _ snapshot: MKMapSnapshotter.Snapshot,
        draw: (MapSnapshotCanvas) -> Void
    ) -> RenderedImage? {
        guard let base = baseImage(of: snapshot) else { return nil }
        let size = snapshot.image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = CGFloat(base.width) / size.width
        guard let context = CGContext(
            data: nil,
            width: base.width,
            height: base.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        context.translateBy(x: 0, y: CGFloat(base.height))
        context.scaleBy(x: scale, y: -scale)
        context.interpolationQuality = .high
        draw(MapSnapshotCanvas(context: context, size: size, snapshot: snapshot))

        guard let image = context.makeImage() else { return nil }
        return RenderedImage(cgImage: image, scale: scale)
    }

    static func configure(_ options: MKMapSnapshotter.Options, colorScheme: ColorScheme) {
        #if os(iOS)
        options.traitCollection = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        #else
        options.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        #endif
    }

    static var systemBlue: CGColor {
        #if os(iOS)
        UIColor.systemBlue.cgColor
        #else
        NSColor.systemBlue.cgColor
        #endif
    }

    static var systemRed: CGColor {
        #if os(iOS)
        UIColor.systemRed.cgColor
        #else
        NSColor.systemRed.cgColor
        #endif
    }

    private static func baseImage(of snapshot: MKMapSnapshotter.Snapshot) -> CGImage? {
        #if os(iOS)
        snapshot.image.cgImage
        #else
        snapshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }
}
