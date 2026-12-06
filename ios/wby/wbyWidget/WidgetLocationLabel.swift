import SwiftUI

struct WidgetLocationLabel: View {
    let entry: WeatherEntry

    var body: some View {
        HStack(spacing: 3) {
            Text(entry.locationName)
                .lineLimit(1)
            if entry.isCurrentLocation {
                Image(systemName: "location.fill")
                    .font(.caption2)
            }
            if entry.isSavedCopy {
                Image(systemName: "icloud.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let warning = entry.topWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(warning.severity.color)
                    .accessibilityLabel(WarningText.spokenTitle(warning))
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}
