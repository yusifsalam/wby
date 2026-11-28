import SwiftUI

/// One day's bar in a sheet's Daily Comparison, scaled against `peak`.
struct ComparisonBar: View {
    let label: String
    let value: Double
    let valueText: String
    let peak: Double
    let highlighted: Bool

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(highlighted ? AnyShapeStyle(.primary) : AnyShapeStyle(.fill.secondary))
                    .frame(width: max(geo.size.width * value / max(peak, 0.001), 72))
                    .overlay(alignment: .leading) {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(highlighted ? AnyShapeStyle(Color(uiColor: .systemBackground)) : AnyShapeStyle(.primary))
                            .padding(.leading, 8)
                    }
            }
            .frame(height: 24)
            Text(valueText)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
        }
    }
}

#Preview {
    VStack(spacing: 8) {
        ComparisonBar(label: "Today", value: 87, valueText: "87%", peak: 100, highlighted: true)
        ComparisonBar(label: "Yesterday", value: 79, valueText: "79%", peak: 100, highlighted: false)
    }
    .padding()
}
