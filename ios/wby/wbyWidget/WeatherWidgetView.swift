import SwiftUI
import WidgetKit

struct WeatherWidgetView: View {
    let entry: WeatherEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var systemColorScheme

    var body: some View {
        content
            .environment(\.colorScheme, colorScheme)
            .containerBackground(for: .widget) {
                LinearGradient(colors: entry.scene.gradientColors, startPoint: .top, endPoint: .bottom)
            }
            .widgetURL(entry.url)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = entry.problem {
            WidgetMessageView(entry: entry, problem: problem)
        } else {
            switch family {
            case .systemMedium: MediumWeatherView(entry: entry)
            case .systemLarge: LargeWeatherView(entry: entry)
            default: SmallWeatherView(entry: entry)
            }
        }
    }

    private var colorScheme: ColorScheme {
        guard renderingMode == .fullColor else { return systemColorScheme }
        return entry.scene == .snow ? .light : .dark
    }
}
