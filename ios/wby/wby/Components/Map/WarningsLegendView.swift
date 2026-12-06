import SwiftUI

/// The legend of the warnings layer: the three colors and how many warnings
/// apply at the selected time. Opens the list of them.
struct WarningsLegendView: View {
    let warnings: [MapWarning]
    let status: WeatherMapViewModel.WarningsStatus
    let time: Date

    @State private var showingList = false
    private let timeZone = TimeZone(identifier: "Europe/Helsinki") ?? .current

    var body: some View {
        Button {
            showingList = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Warnings")
                    .font(.caption2.bold())
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(WarningSeverity.allCases.reversed(), id: \.self) { severity in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(severity.color)
                                .frame(width: 12, height: 8)
                            Text(severity.title)
                        }
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                HStack(spacing: 3) {
                    Text(countText)
                    if !warnings.isEmpty {
                        Image(systemName: "chevron.right")
                    }
                }
                .font(.caption2)
                .foregroundStyle(warnings.isEmpty ? .secondary : .primary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 10)
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(warnings.isEmpty)
        .glassEffect(in: RoundedRectangle(cornerRadius: 10))
        .detailPresentation(isPresented: $showingList, title: "Warnings", systemImage: "exclamationmark.triangle.fill") {
            WarningsDetailView(
                warnings: warnings.map(\.warning),
                timeZone: timeZone,
                now: time,
                footnote: "Warnings issued by the Finnish Meteorological Institute."
            )
        }
    }

    private var countText: String {
        switch (status, warnings.count) {
        case (.loading, _): "Loading…"
        case (.unavailable, _): "Unavailable"
        case (.loaded, 0): "None now"
        case (.loaded, 1): "1 in force"
        case (.loaded, _): "\(warnings.count) in force"
        }
    }
}

#Preview("Warnings Legend") {
    HStack(alignment: .top) {
        WarningsLegendView(
            warnings: WeatherWarning.previewList.map { MapWarning(warning: $0, areas: []) },
            status: .loaded,
            time: Date()
        )
        WarningsLegendView(warnings: [], status: .loaded, time: Date())
        WarningsLegendView(warnings: [], status: .loading, time: Date())
        WarningsLegendView(warnings: [], status: .unavailable, time: Date())
    }
    .padding()
}
