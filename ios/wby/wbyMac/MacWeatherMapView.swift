import CoreLocation
import SwiftUI

struct MacWeatherMapView: View {
    let model: AppModel
    let viewModel: WeatherMapViewModel

    @AppStorage(MapLayerKind.storageKey) private var layer: MapLayerKind = .temperature
    @AppStorage(MapRampStyle.storageKey) private var mapRamp: MapRampStyle = .smooth
    @State private var scrubberHeight: CGFloat = 0
    @Namespace private var glassNamespace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            WeatherMapAppKitBridge(viewModel: viewModel, bottomInset: scrubberHeight + 16)
                .ignoresSafeArea()
                .popover(
                    item: Bindable(viewModel).tappedWarnings,
                    attachmentAnchor: .point(tappedWarningsAnchor)
                ) { tapped in
                    DetailPopover(
                        title: "Warnings",
                        systemImage: "exclamationmark.triangle.fill",
                        size: CGSize(width: 400, height: 520)
                    ) {
                        WarningsDetailView(
                            warnings: tapped.warnings.map(\.warning),
                            timeZone: TimeZone(identifier: "Europe/Helsinki") ?? .current,
                            now: viewModel.selectedTime,
                            footnote: "Warnings issued by the Finnish Meteorological Institute."
                        )
                    }
                }

            GlassEffectContainer(spacing: 4) {
                VStack {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 10) {
                            GlassCloseButton(title: "Close map") { dismiss() }
                            legend
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 10) {
                            layerPicker
                            if let min = viewModel.meta?.minTemp, let max = viewModel.meta?.maxTemp {
                                Text("\(min.displayText())° … \(max.displayText())°")
                                    .font(.caption.bold())
                                    .padding(10)
                                    .glassEffect(in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .layoutPriority(1)
                    }
                    Spacer()
                    TimeScrubberView(viewModel: viewModel)
                        .frame(maxWidth: 680)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrubberHeight = $0 }
                        .glassEffectID("scrubber", in: glassNamespace)
                }
                .padding()
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            viewModel.togglePlayback()
            return .handled
        }
        .task {
            applyLayerFromSettings()
            viewModel.setPreferredCenter(model.locationService.coordinate)
            viewModel.setFavoriteLocations(model.favoritesStore.favorites)
            _ = await model.locationService.requestFreshLocation()
        }
        .onChange(of: layer) {
            applyLayerFromSettings()
        }
        .onChange(of: model.locationService.coordinate.map { "\($0.latitude),\($0.longitude)" }) {
            viewModel.setPreferredCenter(model.locationService.coordinate)
        }
        .onChange(of: model.favoritesStore.favorites) {
            viewModel.setFavoriteLocations(model.favoritesStore.favorites)
        }
    }

    private var tappedWarningsAnchor: UnitPoint {
        guard let anchor = viewModel.tappedWarnings?.anchor else { return .center }
        return UnitPoint(x: anchor.x, y: anchor.y)
    }

    private var layerPicker: some View {
        ViewThatFits(in: .horizontal) {
            segmentedLayerPicker(labelStyle: .titleAndIcon)
            segmentedLayerPicker(labelStyle: .iconOnly)
            layerMenu
        }
    }

    private func segmentedLayerPicker<S: LabelStyle>(labelStyle: S) -> some View {
        Picker("Layer", selection: $layer) {
            ForEach(MapLayerKind.allCases, id: \.self) { layer in
                Label(layer.displayName, systemImage: layer.symbolName)
                    .labelStyle(labelStyle)
                    .help(layer.displayName)
                    .tag(layer)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .padding(6)
        .glassEffect(in: Capsule())
    }

    private var layerMenu: some View {
        Menu {
            Picker("Layer", selection: $layer) {
                ForEach(MapLayerKind.allCases, id: \.self) { layer in
                    Label(layer.displayName, systemImage: layer.symbolName)
                        .tag(layer)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Map layer", systemImage: layer.symbolName)
                .font(.system(size: 17, weight: .medium))
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(.primary)
        .fixedSize()
    }

    @ViewBuilder
    private var legend: some View {
        switch viewModel.selectedLayer {
        case .temperature:
            TemperatureLegendView()
                .glassEffectID("legend", in: glassNamespace)
        case .precipitation, .precipitation24h:
            PrecipitationLegendView(ramp: mapRamp)
                .glassEffectID("legend", in: glassNamespace)
        case .aurora:
            AuroraLegendView(ramp: mapRamp)
                .glassEffectID("legend", in: glassNamespace)
        case .airQuality:
            AirQualityLegendView(ramp: mapRamp)
                .glassEffectID("legend", in: glassNamespace)
        case .warnings:
            WarningsLegendView(
                warnings: viewModel.warningsAtSelectedTime,
                status: viewModel.warningsStatus,
                time: viewModel.selectedTime
            )
                .glassEffectID("legend", in: glassNamespace)
        }
    }

    private func applyLayerFromSettings() {
        withAnimation {
            viewModel.setSelectedLayer(layer)
        }
        viewModel.prefetchTimeline()
    }
}
