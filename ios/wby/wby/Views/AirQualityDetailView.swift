import SwiftUI

/// The expanded air quality card: the index now with where it comes from,
/// the measured pollutants, and the model's forecast by hour and by day.
struct AirQualityDetailView: View {
    let airQuality: AirQualityResponse
    let timeZone: TimeZone

    private var current: AirQualityResponse.Current { airQuality.current }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headline
                nowSection
                if !current.pollutants.measured.isEmpty {
                    pollutantsSection
                }
                if !airQuality.hourly.isEmpty {
                    forecastSection
                }
                if !airQuality.days.isEmpty {
                    daysSection
                }
                Text(Self.about)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .navigationTitle("Air Quality")
        .inlineNavigationTitle()
    }

    private var headline: some View {
        VStack(spacing: 8) {
            Text(current.level.title)
                .font(.title2.weight(.semibold))
            AirQualityMeter(level: current.level, height: 8)
                .frame(maxWidth: 220)
            Text(current.level.healthNote)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var nowSection: some View {
        DetailSection(title: "Now") {
            VStack(spacing: 0) {
                InfoRow(label: "Index", value: AirQualityText.indexText(current.index))
                if let dominant = current.dominant {
                    InfoRowDivider()
                    InfoRow(label: "Main pollutant", value: dominant.name)
                }
                InfoRowDivider()
                if let station = current.station {
                    InfoRow(label: "Station", value: station.name)
                    InfoRowDivider()
                    InfoRow(label: "Distance", value: AirQualityText.distance(station.distanceKm))
                    InfoRowDivider()
                    InfoRow(label: "Measured", value: AirQualityText.time(current.observedAt, timeZone: timeZone))
                } else {
                    InfoRow(label: "Source", value: "SILAM model")
                    InfoRowDivider()
                    InfoRow(label: "Valid", value: AirQualityText.time(current.observedAt, timeZone: timeZone))
                }
            }
        }
    }

    private var pollutantsSection: some View {
        DetailSection(title: "Pollutants") {
            VStack(spacing: 0) {
                ForEach(Array(current.pollutants.measured.enumerated()), id: \.element) { index, pollutant in
                    if index > 0 {
                        InfoRowDivider()
                    }
                    InfoRow(
                        label: "\(pollutant.name) (\(pollutant.symbol))",
                        value: AirQualityText.concentration(current.pollutants.value(pollutant) ?? 0)
                    )
                }
            }
        }
    }

    private var forecastSection: some View {
        DetailSection(title: "Forecast") {
            Text("Hourly index from the SILAM model")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            AirQualityForecastChart(hours: airQuality.hourly, timeZone: timeZone)
                .frame(height: 180)
                .padding(.top, 4)
        }
    }

    private var daysSection: some View {
        DetailSection(title: "Coming Days") {
            VStack(spacing: 0) {
                ForEach(Array(airQuality.days.enumerated()), id: \.element.id) { index, day in
                    if index > 0 {
                        InfoRowDivider()
                    }
                    HStack(spacing: 10) {
                        Text(AirQualityText.dayLabel(day, timeZone: timeZone))
                        Spacer()
                        AirQualityMeter(level: day.level)
                            .frame(width: 56)
                        Text(day.level.title)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 92, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private static let about = """
        FMI's air quality index rates the hourly concentration of each pollutant from 1 (good) to 5 (very poor); \
        the highest of them is the index. Measurements come from FMI's and the municipalities' stations. \
        The forecast is FMI's SILAM model, which covers the whole country but does not see street-level \
        sources such as traffic and street dust.
        """
}

#Preview("Measured") {
    NavigationStack {
        AirQualityDetailView(airQuality: .preview(), timeZone: TimeZone(identifier: "Europe/Helsinki")!)
    }
}

#Preview("Modeled") {
    NavigationStack {
        AirQualityDetailView(airQuality: .preview(measured: false), timeZone: TimeZone(identifier: "Europe/Helsinki")!)
    }
}
