import SwiftUI

struct MacWeatherMapWindow: View {
    let model: AppModel

    @State private var viewModel: WeatherMapViewModel?

    var body: some View {
        ZStack {
            if let viewModel {
                MacWeatherMapView(model: model, viewModel: viewModel)
            }
        }
        .frame(minWidth: 600, minHeight: 480)
        .onAppear {
            viewModel = WeatherMapViewModel(weatherStore: model.weatherStore)
        }
        .onDisappear {
            viewModel?.shutDown()
            viewModel = nil
        }
    }
}
