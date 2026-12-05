import AppIntents
import WidgetKit

struct SelectLocationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Location" }
    static var description: IntentDescription { "Shows the weather for your current location or a saved place." }

    @Parameter(title: "Location")
    var location: WidgetLocationEntity?

    init() {}

    init(location: WidgetLocationEntity) {
        self.location = location
    }
}
