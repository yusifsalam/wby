import SwiftUI

private struct WeatherCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            #if os(iOS)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            #else
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            #endif
            #if os(iOS)
            .background(
                Color.cardBackground,
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            #else
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
            }
            #endif
    }
}

extension View {
    func weatherCard() -> some View {
        modifier(WeatherCardModifier())
    }
}
