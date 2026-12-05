import SwiftUI
import WidgetKit

struct SmallRainView: View {
    let entry: RainEntry
    let summary: NowcastSummary

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(showsSymbol: true)
            content(showsSymbol: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func content(showsSymbol: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetLocationLabel(entry: entry.weatherEntry)
            if showsSymbol {
                Image(systemName: summary.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.title3)
            }
            Text(summary.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            NowcastChart(rates: summary.rates)
                .frame(height: 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .systemSmall) {
    RainWidget()
} timeline: {
    RainEntry.sample
    RainEntry.sample.at(.now.addingTimeInterval(20 * 60))
}
