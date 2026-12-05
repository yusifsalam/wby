import SwiftUI
import WidgetKit

struct NowcastChart: View {
    let rates: [Double?]
    var showsLabels = false

    private static let guideRates = [2.5, 7.6]
    private static let labels = [(0, "Now"), (3, "15"), (6, "30"), (9, "45"), (12, "60")]

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    ForEach(Self.guideRates, id: \.self) { rate in
                        Rectangle()
                            .fill(.secondary.opacity(0.4))
                            .frame(height: 0.5)
                            .offset(y: -geo.size.height * NowcastSummary.level(rate))
                    }
                    Rectangle()
                        .fill(.secondary)
                        .frame(height: 1)
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(rates.indices, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Color.cyan)
                                .frame(height: geo.size.height * NowcastSummary.level(rates[index] ?? 0))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .widgetAccentable()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            if showsLabels {
                GeometryReader { geo in
                    let slotWidth = geo.size.width / CGFloat(max(rates.count, 1))
                    ForEach(Self.labels, id: \.0) { slot, label in
                        Text(label)
                            .fixedSize()
                            .position(x: labelX(slot: slot, slotWidth: slotWidth, width: geo.size.width), y: geo.size.height / 2)
                    }
                }
                .frame(height: 12)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func labelX(slot: Int, slotWidth: CGFloat, width: CGFloat) -> CGFloat {
        let center = slotWidth * (CGFloat(slot) + 0.5)
        return min(max(center, 12), width - 10)
    }
}
