#if !os(macOS)
import SwiftUI
import WidgetKit

struct AccessoryInlineWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        if let problem = entry.problem {
            Label(problem.shortMessage, systemImage: problem.symbolName)
        } else {
            Label(text, systemImage: entry.symbolName)
        }
    }

    private var text: String {
        let temperature = WeatherEntry.degrees(entry.temperature)
        guard let condition = entry.condition else { return temperature }
        return "\(temperature) \(condition)"
    }
}

#Preview(as: .accessoryInline) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
#endif
