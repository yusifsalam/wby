#if !os(macOS)
import SwiftUI
import WidgetKit

struct AccessoryInlineRainView: View {
    let summary: NowcastSummary

    var body: some View {
        Label(summary.short, systemImage: summary.symbolName)
    }
}

#Preview(as: .accessoryInline) {
    RainWidget()
} timeline: {
    RainEntry.sample
}
#endif
