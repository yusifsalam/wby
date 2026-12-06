import SwiftUI
import WidgetKit

struct MediumWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(warning: entry.topWarning)
            content(warning: nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func content(warning: WeatherWarning?) -> some View {
        VStack(spacing: 0) {
            WidgetHeaderView(entry: entry)
            if let warning {
                WidgetWarningLine(warning: warning, entry: entry)
            }
            Spacer(minLength: 4)
            WidgetHourlyStrip(entry: entry)
        }
    }
}

#Preview(as: .systemMedium) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
    WeatherEntry.sample.at(.now.addingTimeInterval(3600))
    WeatherEntry.sample.at(.now.addingTimeInterval(4 * 3600))
}
