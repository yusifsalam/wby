import SwiftUI
import WidgetKit

struct WidgetChrome: ViewModifier {
    let scene: WeatherScene
    let url: URL

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var systemColorScheme

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, colorScheme)
            .containerBackground(for: .widget) {
                LinearGradient(colors: scene.gradientColors, startPoint: .top, endPoint: .bottom)
            }
            .widgetURL(url)
    }

    private var colorScheme: ColorScheme {
        guard renderingMode == .fullColor, showsBackground else { return systemColorScheme }
        return scene == .snow ? .light : .dark
    }
}

extension View {
    func widgetChrome(scene: WeatherScene, url: URL) -> some View {
        modifier(WidgetChrome(scene: scene, url: url))
    }
}
