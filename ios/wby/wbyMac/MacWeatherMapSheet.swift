import SwiftUI

struct MacWeatherMapSheet: View {
    let model: AppModel
    let size: CGSize

    @State private var viewModel: WeatherMapViewModel?

    var body: some View {
        ZStack {
            if let viewModel {
                MacWeatherMapView(model: model, viewModel: viewModel)
            }
        }
        .frame(width: size.width, height: size.height)
        .onAppear {
            viewModel = WeatherMapViewModel(weatherStore: model.weatherStore)
        }
        .onDisappear {
            viewModel?.shutDown()
            viewModel = nil
        }
    }
}
