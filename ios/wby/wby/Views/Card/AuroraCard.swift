import SwiftUI

struct AuroraCard: View {
    let aurora: AuroraResponse
    let timeZone: TimeZone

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
        .detailPresentation(isPresented: $showingDetail, title: "Aurora", systemImage: "sparkles") {
            AuroraDetailView(aurora: aurora, timeZone: timeZone)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            Label("AURORA", systemImage: "sparkles")
                .font(.caption)
                .foregroundStyle(.secondary)
            headline
            #if os(macOS)
            if let history = aurora.history, !history.values.isEmpty {
                AuroraRIndexChart(history: history, timeZone: timeZone)
                    .frame(minHeight: 70, maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            #endif
            nights
        }
        .weatherCard()
    }

    #if os(macOS)
    private static let spacing: CGFloat = 8
    private static let headlineFont: Font = .title2
    private static let nightPadding: CGFloat = 3
    #else
    private static let spacing: CGFloat = 12
    private static let headlineFont: Font = .largeTitle
    private static let nightPadding: CGFloat = 8
    #endif

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(aurora.now?.chance.title ?? "--")
                    .font(Self.headlineFont)
                    .minimumScaleFactor(0.75)
                Text("now")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text(AuroraText.nowSentence(aurora.now))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                #if os(macOS)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                #else
                .fixedSize(horizontal: false, vertical: true)
                #endif
        }
        .accessibilityElement(children: .combine)
    }

    private var nights: some View {
        VStack(spacing: 0) {
            ForEach(Array(aurora.nights.enumerated()), id: \.element.id) { index, night in
                if index > 0 {
                    InfoRowDivider()
                }
                AuroraNightRow(
                    label: AuroraText.nightLabel(night, index: index, timeZone: timeZone),
                    night: night,
                    timeZone: timeZone,
                    verticalPadding: Self.nightPadding
                )
            }
        }
    }
}

#Preview {
    let now = Date()
    let sky = AuroraResponse.Sky(sunElevation: -30, cloudCover: 40)
    ZStack {
        Color(red: 0.05, green: 0.12, blue: 0.3).ignoresSafeArea()
        AuroraCard(
            aurora: AuroraResponse(
                geomagneticLatitude: 63.6,
                kpThreshold: 2,
                timezone: "Europe/Helsinki",
                now: .init(
                    observedAt: now,
                    activity: .medium,
                    chance: .low,
                    sky: sky,
                    stations: [.init(code: "PEL", name: "Pello", r: 80, lowerThreshold: 73, upperThreshold: 285, observedAt: now)]
                ),
                nextHour: nil,
                nights: [
                    .init(date: "2026-12-05", darkHours: 17, activity: .medium, chance: .medium, bestHour: now.addingTimeInterval(3 * 3600), hours: []),
                    .init(date: "2026-12-06", darkHours: 18, activity: .low, chance: .none, bestHour: nil, hours: []),
                    .init(date: "2026-12-07", darkHours: 18, activity: .high, chance: .high, bestHour: now.addingTimeInterval(30 * 3600), hours: []),
                ],
                history: nil
            ),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
        .padding()
    }
}
