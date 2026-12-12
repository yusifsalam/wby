import MapKit
import SwiftUI
import UIKit

struct WeatherMapUIKitBridge: UIViewRepresentable {
    let viewModel: WeatherMapViewModel
    var bottomInset: CGFloat = 0

    func makeCoordinator() -> Coordinator { Coordinator(viewModel: viewModel) }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.pointOfInterestFilter = .includingAll
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false

        viewModel.bind(mapView: mapView)

        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.4
        longPress.delegate = context.coordinator
        mapView.addGestureRecognizer(longPress)

        let doubleTap = UITapGestureRecognizer(target: nil, action: nil)
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator
        mapView.addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.require(toFail: doubleTap)
        tap.delegate = context.coordinator
        mapView.addGestureRecognizer(tap)

        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        guard mapView.layoutMargins.bottom != bottomInset else { return }
        mapView.layoutMargins.bottom = bottomInset
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        private let viewModel: WeatherMapViewModel
        private let previewHaptic = UIImpactFeedbackGenerator(style: .light)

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
                view.alpha = 0
                view.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
                UIView.animate(
                    withDuration: 0.35,
                    delay: 0,
                    usingSpringWithDamping: 0.7,
                    initialSpringVelocity: 0,
                    options: [.allowUserInteraction],
                    animations: {
                        view.alpha = 1
                        view.transform = .identity
                    },
                    completion: nil
                )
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

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began,
                  let mapView = recognizer.view as? MKMapView
            else { return }
            let point = recognizer.location(in: mapView)
            viewModel.dropPreviewPin(at: mapView.convert(point, toCoordinateFrom: mapView), on: mapView)
            previewHaptic.impactOccurred()
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let mapView = recognizer.view as? MKMapView,
                  mapView.bounds.width > 0, mapView.bounds.height > 0
            else { return }
            let point = recognizer.location(in: mapView)
            viewModel.showWarnings(
                at: mapView.convert(point, toCoordinateFrom: mapView),
                anchor: CGPoint(x: point.x / mapView.bounds.width, y: point.y / mapView.bounds.height)
            )
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            var view = touch.view
            while let candidate = view {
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
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
