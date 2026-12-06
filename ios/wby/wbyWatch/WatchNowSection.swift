import SwiftUI

struct WatchNowSection: View {
    let entry: WeatherEntry

    private static let observationValidFor: TimeInterval = 60 * 60

    var body: some View {
        VStack(spacing: 2) {
            if entry.isCurrentLocation {
                Label("MY LOCATION", systemImage: "location.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Image(systemName: entry.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.title2)
                Text(WeatherEntry.degrees(entry.temperature))
                    .font(.system(size: 44, weight: .medium, design: .rounded))
            }

            if let condition = entry.condition {
                Text(condition)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let highLow = entry.highLowText {
                Text(highLow)
                    .font(.footnote)
                    .accessibilityLabel(entry.highLowSpokenText ?? highLow)
            }
            if let details {
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if entry.isSavedCopy {
                Text("Offline · saved data")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private var hasRecentObservation: Bool {
        guard let current = entry.weather?.current, current.resolvedTemperature != nil else { return false }
        return entry.date.timeIntervalSince(current.observedAt) < Self.observationValidFor
    }

    private var feelsLike: Double? {
        hasRecentObservation ? entry.weather?.current.resolvedFeelsLike : entry.currentHour?.feelsLike
    }

    private var wind: (speed: Double, direction: Double?)? {
        if hasRecentObservation, let current = entry.weather?.current, let speed = current.resolvedWindSpeed {
            return (speed, current.resolvedWindDirection)
        }
        guard let hour = entry.currentHour, let speed = hour.windSpeed else { return nil }
        return (speed, hour.windDirection)
    }

    private var details: String? {
        var parts: [String] = []
        if let feelsLike {
            parts.append("Feels \(feelsLike.displayText())°")
        }
        if let wind {
            let speed = "\(Int(wind.speed.rounded())) m/s"
            parts.append(wind.direction.map { "\(speed) \(WindDirection.abbreviation($0))" } ?? speed)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

#Preview {
    WatchNowSection(entry: .sample)
}
