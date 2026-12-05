import SwiftUI
import WidgetKit

struct RainWidgetView: View {
    let entry: RainEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetChrome(scene: entry.weatherEntry.scene, url: entry.weatherEntry.url)
    }

    @ViewBuilder
    private var content: some View {
        if let problem = entry.problem {
            switch family {
            case .accessoryInline:
                Label(problem.shortMessage, systemImage: problem.symbolName)
            case .accessoryRectangular:
                Label(problem.shortMessage, systemImage: problem.symbolName)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            default:
                WidgetMessageView(entry: entry.weatherEntry, problem: problem)
            }
        } else if let summary = entry.summary {
            switch family {
            case .accessoryInline: AccessoryInlineRainView(summary: summary)
            case .accessoryRectangular: AccessoryRectangularRainView(summary: summary)
            case .systemMedium: MediumRainView(entry: entry, summary: summary)
            default: SmallRainView(entry: entry, summary: summary)
            }
        }
    }
}
