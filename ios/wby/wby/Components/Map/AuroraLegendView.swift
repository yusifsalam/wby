import SwiftUI

struct AuroraLegendView: View {
    let ramp: MapRampStyle

    private struct Stop {
        let label: String
        let color: Color

        init(_ label: String, _ red: Double, _ green: Double, _ blue: Double) {
            self.label = label
            color = Color(red: red / 255, green: green / 255, blue: blue / 255)
        }
    }

    private static let stops = [
        Stop("80", 255, 70, 110),
        Stop("60", 250, 230, 70),
        Stop("30", 120, 255, 90),
        Stop("5", 46, 204, 113),
    ]

    private static let height: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Aurora (%)")
                .font(.caption2.bold())
            scale
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("Dark sky only")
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
                LinearGradient(colors: Self.stops.map(\.color), startPoint: .top, endPoint: .bottom)
                    .frame(width: 5, height: Self.height)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(Self.stops.enumerated()), id: \.offset) { index, stop in
                        if index > 0 {
                            Spacer(minLength: 0)
                        }
                        Text(stop.label)
                    }
                }
                .frame(height: Self.height)
            }
        case .stepped:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.stops, id: \.label) { stop in
                    HStack(spacing: 8) {
                        stop.color
                            .frame(width: 5)
                        Text(stop.label)
                    }
                    .frame(height: Self.height / CGFloat(Self.stops.count))
                }
            }
        }
    }
}

#Preview("Aurora Legend") {
    HStack(alignment: .top) {
        AuroraLegendView(ramp: .smooth)
        AuroraLegendView(ramp: .stepped)
    }
}
