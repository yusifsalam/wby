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
            #if !os(macOS)
            case .accessoryInline:
                Label(problem.shortMessage, systemImage: problem.symbolName)
            case .accessoryRectangular:
                Label(problem.shortMessage, systemImage: problem.symbolName)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            #endif
            #if os(watchOS)
            case .accessoryCorner:
                AccessoryCornerRainView(text: problem.shortMessage, symbolName: problem.symbolName)
            default:
                EmptyView()
            #else
            default:
                WidgetMessageView(entry: entry.weatherEntry, problem: problem)
            #endif
            }
        } else if let summary = entry.summary {
            switch family {
            #if !os(macOS)
            case .accessoryInline: AccessoryInlineRainView(summary: summary)
            case .accessoryRectangular: AccessoryRectangularRainView(summary: summary)
            #endif
            #if os(watchOS)
            case .accessoryCorner: AccessoryCornerRainView(text: summary.short, symbolName: summary.symbolName)
            default: EmptyView()
            #else
            case .systemMedium: MediumRainView(entry: entry, summary: summary)
            default: SmallRainView(entry: entry, summary: summary)
            #endif
            }
        }
    }
}
