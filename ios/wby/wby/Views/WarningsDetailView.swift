import SwiftUI

/// Every warning for the place in full: FMI's text, the typical impacts, and
/// the numbers behind the warning.
struct WarningsDetailView: View {
    let warnings: [WeatherWarning]
    let timeZone: TimeZone
    var now = Date()
    var footnote = "Warnings issued by the Finnish Meteorological Institute. Marine warnings are shown for sea areas within 10 km."

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(warnings) { warning in
                    section(warning)
                }
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle("Warnings")
        .inlineNavigationTitle()
    }

    private func section(_ warning: WeatherWarning) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WarningSummaryRow(warning: warning, timeZone: timeZone, now: now)
            Text(warning.details)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let impacts = warning.impacts {
                Text(impacts)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let rows = Self.rows(warning, timeZone: timeZone)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 {
                        InfoRowDivider()
                    }
                    InfoRow(label: row.label, value: row.value)
                }
            }
        }
        .weatherCard()
    }

    static func rows(_ warning: WeatherWarning, timeZone: TimeZone) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = [
            ("From", WarningText.dayAndTime(warning.onset, timeZone: timeZone)),
            ("Until", WarningText.dayAndTime(warning.expires, timeZone: timeZone)),
        ]
        if let probability = warning.probability {
            rows.append(("Probability", "\(Int(probability.rounded()))%"))
        }
        if let speed = warning.windSpeed {
            let from = warning.windDirection.map { " from \(WindDirection.abbreviation($0))" } ?? ""
            rows.append(("Wind", "\(Int(speed.rounded())) m/s\(from)"))
        }
        if let amount = warning.precipitation {
            let period = warning.precipitationPeriod == "hour" ? "h" : "day"
            rows.append(("Precipitation", "\(Int(amount.rounded())) mm/\(period)"))
        }
        if let temperature = warning.temperature {
            rows.append(("Temperature", "\(Int(temperature.rounded()))°"))
        }
        if let height = warning.waveHeight {
            rows.append(("Wave height", "\(height.formatted(.number.precision(.fractionLength(0...1)))) m"))
        }
        if let uv = warning.uvIndex {
            rows.append(("UV index", "\(Int(uv.rounded()))"))
        }
        if !warning.causes.isEmpty {
            rows.append(("Cause", WarningText.causes(warning.causes)))
        }
        rows.append(("Issued", WarningText.dayAndTime(warning.issuedAt, timeZone: timeZone)))
        return rows
    }
}

#Preview {
    NavigationStack {
        WarningsDetailView(warnings: WeatherWarning.previewList, timeZone: TimeZone(identifier: "Europe/Helsinki")!)
    }
}
