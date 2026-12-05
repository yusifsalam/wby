import SwiftUI

/// Four segments filled up to an aurora level, in the level's color.
struct AuroraLevelMeter: View {
    let level: AuroraLevel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...4, id: \.self) { step in
                Capsule()
                    .fill(step <= level.rank ? AnyShapeStyle(level.color) : AnyShapeStyle(.primary.opacity(0.18)))
                    .frame(height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(spacing: 12) {
        ForEach(AuroraLevel.allCases, id: \.self) { level in
            AuroraLevelMeter(level: level).frame(width: 44)
        }
    }
    .padding()
}
