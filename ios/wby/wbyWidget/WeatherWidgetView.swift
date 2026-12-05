import SwiftUI
import WidgetKit

struct WeatherWidgetView: View {
    let entry: WeatherEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetChrome(scene: entry.scene, url: entry.url)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(iOS)
        case .accessoryCircular:
            AccessoryCircularWeatherView(entry: entry)
        case .accessoryRectangular:
            AccessoryRectangularWeatherView(entry: entry)
        case .accessoryInline:
            AccessoryInlineWeatherView(entry: entry)
        #endif
        default:
            if let problem = entry.problem {
                WidgetMessageView(entry: entry, problem: problem)
            } else {
                switch family {
                case .systemMedium: MediumWeatherView(entry: entry)
                case .systemLarge: LargeWeatherView(entry: entry)
                case .systemExtraLarge: ExtraLargeWeatherView(entry: entry)
                default: SmallWeatherView(entry: entry)
                }
            }
        }
    }
}
