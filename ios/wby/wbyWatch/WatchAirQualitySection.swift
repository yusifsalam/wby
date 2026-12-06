import SwiftUI

struct WatchAirQualitySection: View {
    let airQuality: AirQualityResponse

    var body: some View {
        WatchSection(title: "AIR QUALITY", symbolName: "aqi.medium") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(airQuality.current.level.title)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(airQuality.current.level.color)
                Text(AirQualityText.indexText(airQuality.current.index))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            AirQualityMeter(level: airQuality.current.level, height: 4)
            Text(AirQualityText.summary(airQuality))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    ScrollView {
        WatchAirQualitySection(airQuality: .preview())
        WatchAirQualitySection(airQuality: .preview(measured: false))
    }
}
