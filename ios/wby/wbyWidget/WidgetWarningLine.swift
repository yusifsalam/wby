import SwiftUI

/// One line for the entry's first warning: its name and when it applies.
struct WidgetWarningLine: View {
    let warning: WeatherWarning
    let entry: WeatherEntry

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(warning.severity.color)
            Text("\(warning.title) · \(validity)")
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .font(.caption2.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(WarningText.spokenTitle(warning)), \(validity)")
    }

    private var validity: String {
        WarningText.validity(warning, now: entry.date, timeZone: entry.timeZone)
    }
}
