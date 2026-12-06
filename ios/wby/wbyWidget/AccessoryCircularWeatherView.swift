#if !os(macOS)
import SwiftUI
import WidgetKit

struct AccessoryCircularWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        if entry.problem == nil, let temperature = entry.temperature,
           let low = entry.today?.low, let high = entry.today?.high {
            Gauge(value: temperature, in: range(low: low, high: high, temperature: temperature)) {
                Image(systemName: entry.symbolName)
            } currentValueLabel: {
                Text(WeatherEntry.degrees(temperature))
            } minimumValueLabel: {
                Text(low.displayText())
            } maximumValueLabel: {
                Text(high.displayText())
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: entry.problem?.symbolName ?? entry.symbolName)
                        .font(.title3)
                    if entry.problem == nil {
                        Text(WeatherEntry.degrees(entry.temperature))
                            .font(.headline)
                    }
                }
            }
        }
    }

    private func range(low: Double, high: Double, temperature: Double) -> ClosedRange<Double> {
        let lower = min(low, high, temperature)
        let upper = max(low, high, temperature)
        return lower...max(upper, lower + 1)
    }
}

#Preview(as: .accessoryCircular) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
#endif
