import SwiftUI

struct WatchWarningsSection: View {
    let warnings: [WeatherWarning]
    let timeZone: TimeZone
    var now = Date()

    var body: some View {
        WatchSection(title: warnings.count == 1 ? "WARNING" : "WARNINGS", symbolName: "exclamationmark.triangle.fill") {
            ForEach(warnings) { warning in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: warning.event.symbolName)
                            .foregroundStyle(warning.severity.color)
                            .accessibilityHidden(true)
                        Text(warning.title)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.footnote.weight(.medium))
                    Text("\(warning.severity.title) · \(WarningText.validity(warning, now: now, timeZone: timeZone))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(WarningText.spokenTitle(warning)), \(WarningText.validity(warning, now: now, timeZone: timeZone))")
            }
        }
    }
}

#Preview {
    ScrollView {
        WatchWarningsSection(warnings: WeatherWarning.previewList, timeZone: TimeZone(identifier: "Europe/Helsinki")!)
    }
}
