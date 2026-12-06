import SwiftUI

struct WatchHourlySection: View {
    let entry: WeatherEntry

    private static let hourCount = 12
    private static let wetThreshold = 0.1

    var body: some View {
        let hours = entry.upcomingHours(Self.hourCount)
        if !hours.isEmpty {
            WatchSection(title: "HOURLY", symbolName: "clock") {
                VStack(spacing: 6) {
                    ForEach(hours) { hour in
                        row(hour)
                    }
                }
            }
        }
    }

    private func row(_ hour: HourlyForecast) -> some View {
        HStack(spacing: 6) {
            Text(hourText(hour.time))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .leading)
            Image(systemName: entry.symbolName(for: hour))
                .symbolRenderingMode(.multicolor)
                .frame(width: 24)
            Spacer(minLength: 0)
            if let mm = hour.precipitation1h, mm >= Self.wetThreshold {
                Text("\(mm.displayText(decimals: 1)) mm")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.cyan)
            }
            Text(WeatherEntry.degrees(hour.temperature))
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private func hourText(_ date: Date) -> String {
        Self.hourFormatter.timeZone = entry.timeZone
        return Self.hourFormatter.string(from: date)
    }

    private static let hourFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH"
        return f
    }()
}

#Preview {
    ScrollView {
        WatchHourlySection(entry: .sample)
    }
}
