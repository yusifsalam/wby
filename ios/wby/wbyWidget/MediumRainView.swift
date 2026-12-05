import SwiftUI
import WidgetKit

struct MediumRainView: View {
    let entry: RainEntry
    let summary: NowcastSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                WidgetLocationLabel(entry: entry.weatherEntry)
                Spacer(minLength: 8)
                Image(systemName: summary.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.title3)
            }
            Text(summary.title)
                .font(.headline)
                .lineLimit(2)
            Spacer(minLength: 0)
            NowcastChart(rates: summary.rates, showsLabels: true)
                .frame(height: 58)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview(as: .systemMedium) {
    RainWidget()
} timeline: {
    RainEntry.sample
    RainEntry.sample.at(.now.addingTimeInterval(20 * 60))
    RainEntry.sample.at(.now.addingTimeInterval(45 * 60))
}
