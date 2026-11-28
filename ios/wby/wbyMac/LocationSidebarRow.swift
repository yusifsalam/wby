import CoreLocation
import SwiftUI

struct LocationSidebarRow: View {
    let name: String
    let isCurrentLocation: Bool
    let isSelected: Bool
    let coordinate: CLLocationCoordinate2D?
    let weather: WeatherResponse?

    private static let cornerRadius: CGFloat = 12

    private var timeZone: TimeZone {
        weather?.resolvedTimeZone ?? TimeZone(identifier: "Europe/Helsinki")!
    }

    private var scene: WeatherScene {
        guard let coordinate else { return WeatherSymbols.scene(for: weather) }
        return WeatherSymbols.scene(
            for: weather,
            coordinate: coordinate,
            date: .now,
            timeZone: timeZone,
            elevationMeters: 0
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.headline.weight(.bold))
                        .lineLimit(1)
                    subtitle
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                Spacer(minLength: 8)
                Text(weather?.current.resolvedTemperature.map { "\($0.displayText())°" } ?? "--")
                    .font(.system(size: 34, weight: .light))
                    .offset(y: -4)
            }
            Spacer(minLength: 8)
            HStack {
                Text(WeatherSymbols.conditionDescription(from: weather) ?? " ")
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let high = weather?.dailyForecast.first?.high,
                   let low = weather?.dailyForecast.first?.low
                {
                    Text("H:\(high.displayText())°  L:\(low.displayText())°")
                        .monospacedDigit()
                }
            }
            .font(.caption.weight(.medium))
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(height: 96)
        .background {
            LinearGradient(colors: scene.gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Color.black.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(isSelected ? 0.85 : 0.12), lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var subtitle: some View {
        if isCurrentLocation {
            Text("My Location")
        } else {
            TimelineView(.everyMinute) { context in
                Text(Self.localTime(context.date, in: timeZone))
            }
        }
    }

    private static func localTime(_ date: Date, in timeZone: TimeZone) -> String {
        timeFormatter.timeZone = timeZone
        return timeFormatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()
}

#Preview {
    VStack(spacing: 8) {
        LocationSidebarRow(
            name: "Helsinki",
            isCurrentLocation: true,
            isSelected: true,
            coordinate: FavoriteLocation.previewHelsinki.coordinate,
            weather: PreviewData.makeSample()
        )
        LocationSidebarRow(
            name: "Tampere",
            isCurrentLocation: false,
            isSelected: false,
            coordinate: FavoriteLocation.previewTampere.coordinate,
            weather: nil
        )
    }
    .padding(8)
    .frame(width: 280)
}
