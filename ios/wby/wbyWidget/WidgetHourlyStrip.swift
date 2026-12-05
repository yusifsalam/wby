import SwiftUI

struct WidgetHourlyStrip: View {
    let entry: WeatherEntry
    var count = 6

    var body: some View {
        HStack(spacing: 0) {
            column(label: "Now", symbolName: entry.symbolName, temperature: entry.temperature)
            ForEach(entry.upcomingHours(count - 1)) { hour in
                column(label: hourLabel(hour.time), symbolName: entry.symbolName(for: hour), temperature: hour.temperature)
            }
        }
    }

    private func column(label: String, symbolName: String, temperature: Double?) -> some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Image(systemName: symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.callout)
                .frame(height: 18)
            Text(WeatherEntry.degrees(temperature))
                .font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity)
    }

    private func hourLabel(_ date: Date) -> String {
        Self.hourFormatter.timeZone = entry.timeZone
        return Self.hourFormatter.string(from: date)
    }

    private static let hourFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH"
        return formatter
    }()
}
