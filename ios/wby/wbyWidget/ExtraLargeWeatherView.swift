import SwiftUI
import WidgetKit

struct ExtraLargeWeatherView: View {
    let entry: WeatherEntry

    private var days: [DailyForecast] {
        entry.upcomingDays(7)
    }

    private var current: CurrentConditions? {
        entry.weather?.current
    }

    private var summary: NowcastSummary? {
        RainEntry(weatherEntry: entry, nowcast: entry.nowcast).summary
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 10) {
                WidgetHeaderView(entry: entry)
                if let warning = entry.topWarning {
                    WidgetWarningLine(warning: warning, entry: entry)
                }
                WidgetHourlyStrip(entry: entry)
                Divider()
                nowcast
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            VStack(spacing: 0) {
                ForEach(days) { day in
                    DailyForecastCard(
                        forecast: day,
                        overallLow: overallLow,
                        overallHigh: overallHigh,
                        timeZone: entry.timeZone,
                        today: entry.date,
                        rowPadding: 4
                    )
                }
                Spacer(minLength: 6)
                HStack(alignment: .top, spacing: 0) {
                    detail("Feels Like", symbolName: "thermometer.medium", value: WeatherEntry.degrees(current?.resolvedFeelsLike))
                    detail("Wind", symbolName: "wind", value: windText, caption: gustText)
                    detail("Humidity", symbolName: "humidity", value: percentText(current?.resolvedHumidity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var nowcast: some View {
        if let summary {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text(summary.title)
                        .lineLimit(1)
                } icon: {
                    Image(systemName: summary.symbolName)
                        .symbolRenderingMode(.multicolor)
                }
                .font(.subheadline.weight(.semibold))
                NowcastChart(rates: summary.rates, showsLabels: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Label(WidgetProblem.radarUnavailable.message, systemImage: WidgetProblem.radarUnavailable.symbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func detail(_ title: String, symbolName: String, value: String, caption: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbolName)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.medium))
            Text(caption ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var windText: String {
        current?.resolvedWindSpeed.map { "\($0.displayText()) m/s" } ?? "--"
    }

    private var gustText: String? {
        current?.resolvedWindGust.map { "Gusts \($0.displayText()) m/s" }
    }

    private func percentText(_ value: Double?) -> String {
        value.map { "\($0.displayText())%" } ?? "--"
    }

    private var overallLow: Double {
        days.compactMap(\.low).min() ?? 0
    }

    private var overallHigh: Double {
        days.compactMap(\.high).max() ?? 0
    }
}

#Preview(as: .systemExtraLarge) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
    WeatherEntry.sample.at(.now.addingTimeInterval(20 * 60))
}
