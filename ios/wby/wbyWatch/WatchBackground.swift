import SwiftUI

struct WatchBackground: View {
    let scene: WeatherScene?

    var body: some View {
        if let scene {
            LinearGradient(colors: scene.gradientColors, startPoint: .top, endPoint: .bottom)
                .overlay(.black.opacity(scene.prefersLightForeground ? 0.15 : 0.4))
        } else {
            Color.black
        }
    }
}

#Preview {
    WatchBackground(scene: .clearDay)
}
