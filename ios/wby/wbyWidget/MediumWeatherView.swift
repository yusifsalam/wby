import SwiftUI
import WidgetKit

struct MediumWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        VStack(spacing: 0) {
            WidgetHeaderView(entry: entry)
            Spacer(minLength: 4)
            WidgetHourlyStrip(entry: entry)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview(as: .systemMedium) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
    WeatherEntry.sample.at(.now.addingTimeInterval(3600))
    WeatherEntry.sample.at(.now.addingTimeInterval(4 * 3600))
}
