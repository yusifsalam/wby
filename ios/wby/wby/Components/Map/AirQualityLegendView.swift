import SwiftUI

struct AirQualityLegendView: View {
    let ramp: MapRampStyle

    private static let levels = AirQualityLevel.allCases.reversed()
    private static let height: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Air Quality")
                .font(.caption2.bold())
            scale
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Circle()
                    .fill(.secondary)
                    .stroke(.white, lineWidth: 1.5)
                    .frame(width: 9, height: 9)
                Text("Measured")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 10)
        .glassEffect(in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var scale: some View {
        switch ramp {
        case .smooth:
            HStack(alignment: .top, spacing: 8) {
                LinearGradient(colors: Self.levels.map(\.color), startPoint: .top, endPoint: .bottom)
                    .frame(width: 5, height: Self.height)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(Self.levels.enumerated()), id: \.element) { index, level in
                        if index > 0 {
                            Spacer(minLength: 0)
                        }
                        Text(level.title)
                    }
                }
                .frame(height: Self.height)
            }
        case .stepped:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.levels, id: \.self) { level in
                    HStack(spacing: 8) {
                        level.color
                            .frame(width: 5)
                        Text(level.title)
                    }
                    .frame(height: Self.height / CGFloat(Self.levels.count))
                }
            }
        }
    }
}

#Preview("Air Quality Legend") {
    HStack(alignment: .top) {
        AirQualityLegendView(ramp: .smooth)
        AirQualityLegendView(ramp: .stepped)
    }
}
