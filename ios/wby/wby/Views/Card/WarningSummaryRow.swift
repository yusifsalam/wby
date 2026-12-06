import SwiftUI

/// A warning in two lines: its icon in the warning color, its name, and
/// where and when it applies.
struct WarningSummaryRow: View {
    let warning: WeatherWarning
    let timeZone: TimeZone
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: warning.event.symbolName)
                .font(.title3)
                .foregroundStyle(warning.severity.color)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(warning.title)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(WarningText.spokenTitle(warning)), \(subtitle)")
    }

    private var subtitle: String {
        "\(warning.severity.title) · \(warning.area) · \(WarningText.validity(warning, now: now, timeZone: timeZone))"
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        ForEach(WeatherWarning.previewList) { warning in
            WarningSummaryRow(warning: warning, timeZone: TimeZone(identifier: "Europe/Helsinki")!, now: Date())
        }
    }
    .padding()
}
