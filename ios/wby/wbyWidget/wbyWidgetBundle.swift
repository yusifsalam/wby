import SwiftUI
import WidgetKit

@main
struct wbyWidgetBundle: WidgetBundle {
    var body: some Widget {
        WeatherWidget()
        RainWidget()
    }
}
