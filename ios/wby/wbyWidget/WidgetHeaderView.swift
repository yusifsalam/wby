import SwiftUI
import WidgetKit

struct WidgetHeaderView: View {
    let entry: WeatherEntry

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                WidgetLocationLabel(entry: entry)
                Text(WeatherEntry.degrees(entry.temperature))
                    .font(.system(size: 40, weight: .light))
                    .widgetAccentable()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Image(systemName: entry.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.title3)
                if let condition = entry.condition {
                    Text(condition)
                        .lineLimit(1)
                }
                if let highLow = entry.highLowText {
                    Text(highLow)
                        .accessibilityLabel(entry.highLowSpokenText ?? highLow)
                }
            }
            .font(.caption.weight(.semibold))
        }
    }
}
