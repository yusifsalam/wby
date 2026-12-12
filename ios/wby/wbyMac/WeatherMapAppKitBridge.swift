import AppKit
import MapKit
import SwiftUI

struct WeatherMapAppKitBridge: NSViewRepresentable {
    let viewModel: WeatherMapViewModel
    var bottomInset: CGFloat = 0

    func makeCoordinator() -> Coordinator { Coordinator(viewModel: viewModel) }

    func makeNSView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.pointOfInterestFilter = .includingAll
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.showsZoomControls = true

        viewModel.bind(mapView: mapView)

        let secondaryClick = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSecondaryClick(_:))
        )
        secondaryClick.buttonMask = 0x2
        secondaryClick.delegate = context.coordinator
        mapView.addGestureRecognizer(secondaryClick)

        let press = NSPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePress(_:))
        )
        press.minimumPressDuration = 0.5
        press.delegate = context.coordinator
        mapView.addGestureRecognizer(press)

        let doubleClick = NSClickGestureRecognizer(target: nil, action: nil)
        doubleClick.numberOfClicksRequired = 2
        doubleClick.delegate = context.coordinator
        mapView.addGestureRecognizer(doubleClick)
        context.coordinator.doubleClick = doubleClick

        let click = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleClick(_:))
        )
        click.delegate = context.coordinator
        mapView.addGestureRecognizer(click)
        context.coordinator.click = click

        return mapView
    }

    func updateNSView(_ mapView: MKMapView, context: Context) {
        guard mapView.additionalSafeAreaInsets.bottom != bottomInset else { return }
        mapView.additionalSafeAreaInsets.bottom = bottomInset
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, NSGestureRecognizerDelegate {
        private let viewModel: WeatherMapViewModel
        weak var click: NSClickGestureRecognizer?
        weak var doubleClick: NSClickGestureRecognizer?

        init(viewModel: WeatherMapViewModel) {
            self.viewModel = viewModel
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            viewModel.handleRegionDidChange(on: mapView)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let temperatureOverlay = overlay as? TemperatureImageOverlay {
                return TemperatureOverlayRenderer(overlay: temperatureOverlay)
            }
            if let warningsRenderer = WarningsMapOverlay.renderer(for: overlay) {
                return warningsRenderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            for view in views where view.annotation is PreviewPinAnnotation {
                view.alphaValue = 0
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.3
                    view.animator().alphaValue = 1
                }
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let preview = annotation as? PreviewPinAnnotation {
                let view = dequeueBubbleView(
                    in: mapView,
                    reuseID: BubbleAnnotationView.previewReuseID,
                    annotation: annotation
                )
                view.annotation = preview
                view.configurePreview(with: preview, onTap: { [weak self, weak mapView] in
                    guard let self, let mapView else { return }
                    self.viewModel.dismissPreview(on: mapView)
                })
                return view
            }

            if let favorite = annotation as? FavoritePinAnnotation {
                let view = dequeueBubbleView(
                    in: mapView,
                    reuseID: BubbleAnnotationView.favoriteReuseID,
                    annotation: annotation
                )
                view.annotation = favorite
                view.configureFavorite(with: favorite)
                return view
            }

            if let station = annotation as? AirQualityStationAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: AirQualityStationAnnotationView.reuseID) as? AirQualityStationAnnotationView
                    ?? AirQualityStationAnnotationView(annotation: station, reuseIdentifier: AirQualityStationAnnotationView.reuseID)
                view.configure(with: station)
                return view
            }
            return nil
        }

        private func dequeueBubbleView(
            in mapView: MKMapView,
            reuseID: String,
            annotation: MKAnnotation
        ) -> BubbleAnnotationView {
            if let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? BubbleAnnotationView {
                return view
            }
            return BubbleAnnotationView(annotation: annotation, reuseIdentifier: reuseID)
        }

        @objc func handleSecondaryClick(_ recognizer: NSClickGestureRecognizer) {
            dropPin(from: recognizer)
        }

        @objc func handlePress(_ recognizer: NSPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            dropPin(from: recognizer)
        }

        @objc func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let mapView = recognizer.view as? MKMapView,
                  mapView.bounds.width > 0, mapView.bounds.height > 0
            else { return }
            let point = recognizer.location(in: mapView)
            let y = mapView.isFlipped ? point.y : mapView.bounds.height - point.y
            viewModel.showWarnings(
                at: mapView.convert(point, toCoordinateFrom: mapView),
                anchor: CGPoint(x: point.x / mapView.bounds.width, y: y / mapView.bounds.height)
            )
        }

        private func dropPin(from recognizer: NSGestureRecognizer) {
            guard let mapView = recognizer.view as? MKMapView else { return }
            let point = recognizer.location(in: mapView)
            viewModel.dropPreviewPin(at: mapView.convert(point, toCoordinateFrom: mapView), on: mapView)
        }

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldAttemptToRecognizeWith event: NSEvent
        ) -> Bool {
            guard let mapView = gestureRecognizer.view as? MKMapView,
                  let hit = mapView.hitTest(mapView.convert(event.locationInWindow, from: nil))
            else { return true }
            var view: NSView? = hit
            while let candidate = view, candidate !== mapView {
                if let annotationView = candidate as? MKAnnotationView,
                   annotationView.annotation is PreviewPinAnnotation || annotationView.annotation is FavoritePinAnnotation
                {
                    return false
                }
                view = candidate.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRequireFailureOf other: NSGestureRecognizer
        ) -> Bool {
            gestureRecognizer === click && other === doubleClick
        }

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: NSGestureRecognizer
        ) -> Bool { true }
    }
}
