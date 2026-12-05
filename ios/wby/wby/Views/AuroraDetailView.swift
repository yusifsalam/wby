import SwiftUI

/// The expanded aurora card: the chance now with the magnetometer chart, the
/// next hour from NOAA's OVATION, and the coming nights from the Kp forecast.
struct AuroraDetailView: View {
    let aurora: AuroraResponse
    let timeZone: TimeZone

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headline
                magneticActivity
                if let now = aurora.now {
                    nowSection(now)
                }
                if let next = aurora.nextHour {
                    nextHourSection(next)
                }
                if !aurora.nights.isEmpty {
                    nightsSection
                }
                Text(about)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle("Aurora")
        .inlineNavigationTitle()
    }

    private var headline: some View {
        VStack(spacing: 6) {
            Text(aurora.now.map { "\($0.chance.title) chance now" } ?? "No data now")
                .font(.title2.weight(.semibold))
            Text(AuroraText.nowSentence(aurora.now))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var magneticActivity: some View {
        if let history = aurora.history, !history.values.isEmpty {
            DetailSection(title: "Magnetic Activity") {
                Text("R-index at \(history.station.name), last 24 hours")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                AuroraRIndexChart(history: history, timeZone: timeZone)
                    .frame(height: 180)
                    .padding(.top, 4)
            }
        }
    }

    private func nowSection(_ now: AuroraResponse.Now) -> some View {
        DetailSection(title: "Now") {
            VStack(spacing: 0) {
                InfoRow(label: "Activity", value: now.activity.title)
                InfoRowDivider()
                InfoRow(label: "Sky", value: Self.skyText(now.sky))
                ForEach(now.stations) { station in
                    InfoRowDivider()
                    InfoRow(
                        label: station.name,
                        value: "R \(Int(station.r.rounded())) of \(Int(station.lowerThreshold))–\(Int(station.upperThreshold))"
                    )
                }
                InfoRowDivider()
                InfoRow(label: "Measured", value: AuroraText.time(now.observedAt, timeZone: timeZone))
            }
        }
    }

    private func nextHourSection(_ next: AuroraResponse.NextHour) -> some View {
        DetailSection(title: "Next Hour") {
            VStack(spacing: 0) {
                InfoRow(label: "Aurora probability", value: "\(Int(next.probability.rounded()))%")
                InfoRowDivider()
                InfoRow(label: "Activity", value: next.activity.title)
                InfoRowDivider()
                InfoRow(label: "Chance", value: next.chance.title)
                InfoRowDivider()
                InfoRow(label: "Sky", value: Self.skyText(next.sky))
            }
        }
    }

    private var nightsSection: some View {
        DetailSection(title: "Coming Nights") {
            VStack(spacing: 0) {
                ForEach(Array(aurora.nights.enumerated()), id: \.element.id) { index, night in
                    if index > 0 {
                        InfoRowDivider()
                    }
                    nightRow(night, label: AuroraText.nightLabel(night, index: index, timeZone: timeZone))
                }
            }
        }
    }

    private func nightRow(_ night: AuroraResponse.Night, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AuroraNightRow(label: label, night: night, timeZone: timeZone, verticalPadding: 0)
            if night.darkHours > 0 {
                Text(nightSummary(night))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
    }

    private func nightSummary(_ night: AuroraResponse.Night) -> String {
        var parts: [String] = []
        if let kp = night.hours.map(\.kp).max() {
            parts.append("Kp up to \(kp.formatted(.number.precision(.fractionLength(0...1))))")
        }
        parts.append("\(night.activity.title.lowercased()) activity")
        let clear = night.hours.filter { ($0.sky.cloudCover ?? 0) < 60 }.count
        if !night.hours.isEmpty {
            parts.append(clear == 0 ? "cloudy" : clear == night.hours.count ? "clear" : "clear \(clear) of \(night.hours.count) dark hours")
        }
        return parts.joined(separator: " · ")
    }

    private var about: String {
        "Now: FMI magnetometers. Next hour: NOAA's OVATION model. Nights: NOAA's Kp forecast; here aurora shows from Kp \(aurora.kpThreshold + 1). The chance also needs darkness and a clear sky."
    }

    static func skyText(_ sky: AuroraResponse.Sky) -> String {
        let light: String = switch sky.sunElevation {
        case 0...: "Daylight"
        case -6..<0: "Too light"
        case -12 ..< -6: "Twilight"
        default: "Dark"
        }
        guard let cloud = sky.cloudCover else { return light }
        return "\(light), \(Int(cloud.rounded()))% cloud"
    }
}

#Preview {
    let now = Date()
    let sky = AuroraResponse.Sky(sunElevation: -30, cloudCover: 40)
    NavigationStack {
        AuroraDetailView(
            aurora: AuroraResponse(
                geomagneticLatitude: 59.6,
                kpThreshold: 4,
                timezone: "Europe/Helsinki",
                now: .init(
                    observedAt: now,
                    activity: .medium,
                    chance: .low,
                    sky: sky,
                    stations: [
                        .init(code: "HAN", name: "Hankasalmi", r: 70, lowerThreshold: 63, upperThreshold: 140, observedAt: now),
                        .init(code: "TAR", name: "Tartu", r: 40, lowerThreshold: 55, upperThreshold: 100, observedAt: now),
                    ]
                ),
                nextHour: .init(observedAt: now, forecastAt: now.addingTimeInterval(3600), probability: 12, activity: .low, chance: .low, sky: sky),
                nights: [
                    .init(date: "2026-12-05", darkHours: 15, activity: .medium, chance: .low, bestHour: now.addingTimeInterval(3 * 3600), hours: [
                        .init(time: now.addingTimeInterval(3 * 3600), kp: 5.33, predicted: true, activity: .medium, chance: .low, sky: sky),
                    ]),
                    .init(date: "2026-12-06", darkHours: 16, activity: .none, chance: .none, bestHour: nil, hours: []),
                ],
                history: .init(
                    station: .init(code: "HAN", name: "Hankasalmi", lowerThreshold: 63, upperThreshold: 140),
                    values: (0..<288).map { .init(time: now.addingTimeInterval(Double($0 - 288) * 300), r: Double($0 % 90)) }
                )
            ),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
    }
}
