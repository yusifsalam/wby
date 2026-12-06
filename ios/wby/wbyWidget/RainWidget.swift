import SwiftUI
import WidgetKit

struct RainWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "RainNowcastWidget",
            intent: SelectLocationIntent.self,
            provider: RainTimelineProvider()
        ) { entry in
            RainWidgetView(entry: entry)
        }
        .configurationDisplayName("Next-Hour Precipitation")
        .description("When rain or snow starts or stops in the next hour, from radar.")
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    private static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]
    #elseif os(watchOS)
    private static let families: [WidgetFamily] = [.accessoryRectangular, .accessoryInline, .accessoryCorner]
    #else
    private static let families: [WidgetFamily] = [.systemSmall, .systemMedium]
    #endif
}
