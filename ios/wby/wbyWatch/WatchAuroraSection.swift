import SwiftUI

struct WatchAuroraSection: View {
    let aurora: AuroraResponse
    let timeZone: TimeZone

    private static let nightCount = 3

    var body: some View {
        WatchSection(title: "AURORA", symbolName: "sparkles") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(aurora.now?.chance.title ?? "--")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(chanceColor(aurora.now?.chance))
                Text("now")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Text(AuroraText.nowSentence(aurora.now))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(aurora.nights.prefix(Self.nightCount).enumerated()), id: \.element.id) { index, night in
                HStack {
                    Text(AuroraText.nightLabel(night, index: index, timeZone: timeZone))
                    Spacer(minLength: 4)
                    Text(night.darkHours > 0 ? night.chance.title : "No darkness")
                        .foregroundStyle(night.darkHours > 0 ? chanceColor(night.chance) : .secondary)
                }
                .font(.footnote)
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func chanceColor(_ level: AuroraLevel?) -> Color {
        guard let level, level > .none else { return .primary }
        return level.color
    }
}

#Preview {
    let now = Date()
    let sky = AuroraResponse.Sky(sunElevation: -30, cloudCover: 40)
    ScrollView {
        WatchAuroraSection(
            aurora: AuroraResponse(
                geomagneticLatitude: 63.6,
                kpThreshold: 2,
                timezone: "Europe/Helsinki",
                now: .init(observedAt: now, activity: .medium, chance: .low, sky: sky, stations: []),
                nextHour: nil,
                nights: [
                    .init(date: "2026-12-05", darkHours: 17, activity: .medium, chance: .medium, bestHour: nil, hours: []),
                    .init(date: "2026-12-06", darkHours: 18, activity: .low, chance: .none, bestHour: nil, hours: []),
                    .init(date: "2026-12-07", darkHours: 18, activity: .high, chance: .high, bestHour: nil, hours: []),
                ],
                history: nil
            ),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
    }
}
