import SwiftUI

/// FMI's warnings for the place: the first one in full, the rest counted.
/// Opens the list of all of them.
struct WarningsCard: View {
    let warnings: [WeatherWarning]
    let timeZone: TimeZone
    var now = Date()

    @State private var showingDetail = false

    var body: some View {
        Button {
            showingDetail = true
        } label: {
            card.overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(16)
            }
        }
        .buttonStyle(.plain)
        .detailPresentation(isPresented: $showingDetail, title: "Warnings", systemImage: "exclamationmark.triangle.fill") {
            WarningsDetailView(warnings: warnings, timeZone: timeZone, now: now)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(warnings.count == 1 ? "WARNING" : "WARNINGS", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let first = warnings.first {
                WarningSummaryRow(warning: first, timeZone: timeZone, now: now)
                Text(first.details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    #if !os(macOS)
                    .fixedSize(horizontal: false, vertical: true)
                    #endif
            }
            #if os(macOS)
            Spacer(minLength: 0)
            #endif
            if warnings.count > 1 {
                Text(warnings.count == 2 ? "1 more warning" : "\(warnings.count - 1) more warnings")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .weatherCard()
    }
}

#Preview("Several") {
    ZStack {
        Color(red: 0.05, green: 0.12, blue: 0.3).ignoresSafeArea()
        WarningsCard(warnings: WeatherWarning.previewList, timeZone: TimeZone(identifier: "Europe/Helsinki")!)
            .padding()
    }
}

#Preview("Red") {
    ZStack {
        Color(red: 0.05, green: 0.12, blue: 0.3).ignoresSafeArea()
        WarningsCard(
            warnings: [.preview(
                event: .thunderstorm, severity: .red, title: "Severe thunderstorm warning",
                details: "Severe thunderstorm warning: Very strong thunderstorm gusts, 30 m/s, in the afternoon.",
                lasts: 3 * 3600
            )],
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
        .padding()
    }
}

#Preview("Marine") {
    ZStack {
        Color(red: 0.05, green: 0.12, blue: 0.3).ignoresSafeArea()
        WarningsCard(warnings: [WeatherWarning.previewList[2]], timeZone: TimeZone(identifier: "Europe/Helsinki")!)
            .padding()
    }
}
