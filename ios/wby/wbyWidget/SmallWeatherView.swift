import SwiftUI
import WidgetKit

struct SmallWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetLocationLabel(entry: entry)
            Text(WeatherEntry.degrees(entry.temperature))
                .font(.system(size: 44, weight: .light))
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Spacer(minLength: 0)
            Image(systemName: entry.symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.title3)
                .padding(.bottom, 2)
            if let condition = entry.condition {
                Text(condition)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let highLow = entry.highLowText {
                Text(highLow)
                    .accessibilityLabel(entry.highLowSpokenText ?? highLow)
            }
        }
        .font(.caption.weight(.semibold))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview(as: .systemSmall) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
