import SwiftUI

/// One night on the aurora card: its chance as a meter and a word, and the
/// best hour.
struct AuroraNightRow: View {
    let label: String
    let night: AuroraResponse.Night
    let timeZone: TimeZone
    var verticalPadding: CGFloat = 8

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            if night.darkHours == 0 {
                Text("Too light")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                AuroraLevelMeter(level: night.chance)
                    .frame(width: 44)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(minWidth: 108, alignment: .trailing)
            }
        }
        .padding(.vertical, verticalPadding)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        guard let best = night.bestHour, night.chance > .none else { return night.chance.title }
        return "\(night.chance.title) · \(AuroraText.time(best, timeZone: timeZone))"
    }
}
