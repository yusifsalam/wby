#if os(watchOS)
import SwiftUI
import WidgetKit

struct AccessoryCornerRainView: View {
    let text: String
    let symbolName: String

    var body: some View {
        Image(systemName: symbolName)
            .font(.title2)
            .widgetAccentable()
            .widgetLabel(text)
    }
}

#Preview(as: .accessoryCorner) {
    RainWidget()
} timeline: {
    RainEntry.sample
}
#endif
