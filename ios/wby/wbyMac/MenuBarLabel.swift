import SwiftUI

struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let weather = model.menuBarLocation.flatMap(model.weather(for:))
        HStack(spacing: 4) {
            Image(systemName: SmartSymbol.systemImageName(for: WeatherSymbols.primarySymbol(from: weather)))
            if let temperature = weather?.current.resolvedTemperature {
                Text("\(temperature.displayText())°")
            }
        }
        .task {
            await model.keepMenuBarWeatherFresh()
        }
    }
}
