#if !os(macOS)
import SwiftUI
import WidgetKit

struct AccessoryRectangularRainView: View {
    let summary: NowcastSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(summary.short, systemImage: summary.symbolName)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .widgetAccentable()
            NowcastChart(rates: summary.rates)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .accessoryRectangular) {
    RainWidget()
} timeline: {
    RainEntry.sample
}
#endif
