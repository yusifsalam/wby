import SwiftUI

struct WatchRainSection: View {
    let summary: NowcastSummary

    var body: some View {
        WatchSection(title: "NEXT HOUR", symbolName: summary.symbolName) {
            Text(summary.title)
                .font(.footnote.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            NowcastChart(rates: summary.rates, showsLabels: true)
                .frame(height: 54)
        }
    }
}

#Preview {
    WatchRainSection(summary: RainEntry.sample.summary!)
}
