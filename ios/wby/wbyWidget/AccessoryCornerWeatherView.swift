#if os(watchOS)
import SwiftUI
import WidgetKit

struct AccessoryCornerWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        if let problem = entry.problem {
            Image(systemName: problem.symbolName)
                .font(.title2)
                .widgetLabel(problem.shortMessage)
        } else if let temperature = entry.temperature, let low = entry.today?.low, let high = entry.today?.high {
            Text(WeatherEntry.degrees(temperature))
                .font(.title2)
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: temperature, in: range(low: low, high: high, temperature: temperature)) {
                        Image(systemName: entry.symbolName)
                    } currentValueLabel: {
                        Text(WeatherEntry.degrees(temperature))
                    } minimumValueLabel: {
                        Text(low.displayText())
                    } maximumValueLabel: {
                        Text(high.displayText())
                    }
                }
        } else {
            Image(systemName: entry.symbolName)
                .font(.title2)
                .widgetLabel(WeatherEntry.degrees(entry.temperature))
        }
    }

    private func range(low: Double, high: Double, temperature: Double) -> ClosedRange<Double> {
        let lower = min(low, high, temperature)
        let upper = max(low, high, temperature)
        return lower...max(upper, lower + 1)
    }
}

#Preview(as: .accessoryCorner) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
#endif
