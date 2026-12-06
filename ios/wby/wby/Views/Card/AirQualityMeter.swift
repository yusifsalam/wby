import SwiftUI

/// Five segments filled up to an air quality level, in the level's color.
struct AirQualityMeter: View {
    let level: AirQualityLevel
    var height: CGFloat = 6

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { step in
                Capsule()
                    .fill(step <= level.rank ? AnyShapeStyle(level.color) : AnyShapeStyle(.primary.opacity(0.18)))
                    .frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 12) {
        ForEach(AirQualityLevel.allCases, id: \.self) { level in
            AirQualityMeter(level: level).frame(width: 120)
        }
    }
    .padding()
}
