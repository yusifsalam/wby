#if !os(macOS)
import SwiftUI
import WidgetKit

struct AccessoryRectangularWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(entry.locationName)
                    .lineLimit(1)
                if entry.isCurrentLocation {
                    Image(systemName: "location.fill")
                        .font(.caption2)
                }
            }
            .font(.headline)
            .widgetAccentable()

            if let problem = entry.problem {
                Label(problem.shortMessage, systemImage: problem.symbolName)
                    .font(.subheadline)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: entry.symbolName)
                    Text(WeatherEntry.degrees(entry.temperature))
                    if let condition = entry.condition {
                        Text(condition)
                            .lineLimit(1)
                    }
                }
                .font(.subheadline)
                if let highLow = entry.highLowText {
                    Text(highLow)
                        .font(.subheadline)
                        .accessibilityLabel(entry.highLowSpokenText ?? highLow)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .accessoryRectangular) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
#endif
