import SwiftUI

/// Renders the shared backdrop behind the paging weather views. It owns the
/// reads of the pager model (the current page's background, its
/// high-frequency scroll offset, and whether the map covers the pages), so
/// those changes re-evaluate only this view rather than `ContentView`.
struct RootBackgroundView: View {
    let dynamicEffectsEnabled: Bool
    let isCovered: Bool
    let currentPageID: WeatherPageID
    let pager: WeatherPagerModel

    private var sunFade: Double {
        let distance = max(0, pager.offsets[currentPageID] ?? 0)
        let fadeEnd: CGFloat = 140
        let fade = 1 - min(distance / fadeEnd, 1)
        return (Double(fade) * 12).rounded() / 12
    }

    var body: some View {
        let state = pager.backgrounds[currentPageID]
        let gradientScene = state?.scene ?? .clearDay
        ZStack {
            LinearGradient(
                colors: gradientScene.gradientColors,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .id(gradientScene)
            .transition(.opacity)

            if dynamicEffectsEnabled, let state {
                WeatherBackgroundView(state: state, sunFade: sunFade, isCovered: isCovered || pager.showingMap)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1.5), value: state?.scene)
    }
}
