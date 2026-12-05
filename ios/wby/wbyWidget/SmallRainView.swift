import SwiftUI
import WidgetKit

struct SmallRainView: View {
    let entry: RainEntry
    let summary: NowcastSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetLocationLabel(entry: entry.weatherEntry)
            Image(systemName: summary.symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.title3)
            Text(summary.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            NowcastChart(rates: summary.rates)
                .frame(height: 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview(as: .systemSmall) {
    RainWidget()
} timeline: {
    RainEntry.sample
    RainEntry.sample.at(.now.addingTimeInterval(20 * 60))
}
