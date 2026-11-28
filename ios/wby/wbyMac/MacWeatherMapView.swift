import CoreLocation
import SwiftUI

struct MacWeatherMapView: View {
    let model: AppModel

    @AppStorage(MapLayerKind.storageKey) private var layer: MapLayerKind = .temperature
    @AppStorage(MapRampStyle.storageKey) private var mapRamp: MapRampStyle = .smooth
    @State private var viewModel: WeatherMapViewModel
    @State private var scrubberHeight: CGFloat = 0
    @Namespace private var glassNamespace

    init(model: AppModel) {
        self.model = model
        _viewModel = State(wrappedValue: WeatherMapViewModel(weatherStore: model.weatherStore))
    }

    var body: some View {
        ZStack {
            WeatherMapAppKitBridge(viewModel: viewModel, bottomInset: scrubberHeight + 16)
                .ignoresSafeArea()

            GlassEffectContainer(spacing: 4) {
                VStack {
                    HStack(alignment: .top) {
                        legend
                        Spacer()
                        if let min = viewModel.meta?.minTemp, let max = viewModel.meta?.maxTemp {
                            Text("\(min.displayText())° … \(max.displayText())°")
                                .font(.caption.bold())
                                .padding(10)
                                .glassEffect(in: RoundedRectangle(cornerRadius: 10))
                        }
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
        .frame(minWidth: 600, minHeight: 480)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Layer", selection: $layer) {
                    ForEach(MapLayerKind.allCases, id: \.self) { layer in
                        Label(layer.displayName, systemImage: layer.symbolName)
                            .tag(layer)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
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

    @ViewBuilder
    private var legend: some View {
        if viewModel.selectedLayer == .temperature {
            TemperatureLegendView()
                .glassEffectID("legend", in: glassNamespace)
        } else {
            PrecipitationLegendView(ramp: mapRamp)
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
