import SwiftUI

struct DailyForecastCard: View {
    let forecast: DailyForecast
    let overallLow: Double
    let overallHigh: Double
    let timeZone: TimeZone
    var today = Date()
    var rowPadding: CGFloat = 8
    private let minimumBarFraction = 0.03

    #if os(macOS) && !WIDGET_EXTENSION
    private let textFont = Font.title3.weight(.medium)
    private let symbolFont = Font.title2
    private let dayWidth: CGFloat = 80
    private let symbolWidth: CGFloat = 44
    private let tempWidth: CGFloat = 44
    private let barHeight: CGFloat = 5
    #elseif os(watchOS)
    private let textFont = Font.footnote
    private let symbolFont = Font.footnote
    private let dayWidth: CGFloat = 42
    private let symbolWidth: CGFloat = 22
    private let tempWidth: CGFloat = 28
    private let barHeight: CGFloat = 4
    #else
    private let textFont = Font.body
    private let symbolFont = Font.body
    private let dayWidth: CGFloat = 64
    private let symbolWidth: CGFloat = 40
    private let tempWidth: CGFloat = 36
    private let barHeight: CGFloat = 4
    #endif

    var body: some View {
        HStack {
            Text(dayName)
                .lineLimit(1)
                .foregroundStyle(.primary)
                .frame(width: dayWidth, alignment: .leading)

            VStack(spacing: 2) {
                Image(systemName: symbolName)
                    .font(symbolFont)
                    .symbolRenderingMode(.multicolor)
                #if os(macOS) && !WIDGET_EXTENSION
                if let rainChance {
                    Text(DayDetail.formatPercent(rainChance))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.cyan)
                }
                #endif
            }
            .frame(width: symbolWidth)

            Text(formatTemp(forecast.low))
                .foregroundStyle(.secondary)
                .frame(width: tempWidth, alignment: .trailing)

            temperatureBar
                .frame(height: barHeight)

            Text(formatTemp(forecast.high))
                .foregroundStyle(.primary)
                .frame(width: tempWidth, alignment: .trailing)
        }
        .font(textFont)
        .padding(.vertical, rowPadding)
    }

    private var dayName: String {
        guard let date = forecast.displayDate(timeZone: timeZone) else { return forecast.date }
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: today) { return "Today" }
        let formatter = Self.weekdayFormatter
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    // Cached: DateFormatter is expensive to allocate, and dayName runs once per
    // row on every body pass.
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f
    }()

    private var rainChance: Double? {
        guard let chance = forecast.rainChance, chance.rounded() >= 20 else { return nil }
        return chance
    }

    private var symbolName: String {
        SmartSymbol.systemImageName(for: forecast.symbol)
    }

    private var temperatureBar: some View {
        GeometryReader { geo in
            let lo = forecast.low ?? overallLow
            let hi = forecast.high ?? overallHigh
            let range = max(overallHigh - overallLow, 1)
            let startTemp = min(lo, hi)
            let endTemp = max(lo, hi)
            let startFraction = min(max((startTemp - overallLow) / range, 0), 1)
            let rawEndFraction = min(max((endTemp - overallLow) / range, 0), 1)
            let endFraction = max(rawEndFraction, min(startFraction + minimumBarFraction, 1))

            Capsule()
                .fill(Color.primary.opacity(0.16))
                .overlay(alignment: .leading) {
                    windowTemperatureGradient
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(alignment: .leading) {
                            Capsule()
                                .frame(width: geo.size.width * (endFraction - startFraction))
                                .offset(x: geo.size.width * startFraction)
                        }
                }
        }
    }

    private var windowTemperatureGradient: LinearGradient {
        let low = min(overallLow, overallHigh)
        let high = max(overallLow, overallHigh)
        let mid = (low + high) / 2

        return LinearGradient(
            colors: [TemperatureColor.color(for: low), TemperatureColor.color(for: mid), TemperatureColor.color(for: high)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func formatTemp(_ temp: Double?) -> String {
        guard let temp else { return "--" }
        return "\(temp.displayText())°"
    }
}

#Preview {
    VStack(spacing: 0) {
        ForEach(sampleForecasts) { day in
            DailyForecastCard(
                forecast: day,
                overallLow: -8,
                overallHigh: 3,
                timeZone: TimeZone(identifier: "Europe/Helsinki")!
            )
            Divider()
        }
    }
    .padding()
}

private let sampleForecasts = [
    DailyForecast(date: "2026-02-15", high: 0, low: -5, symbol: "3", windSpeedAvg: 4.1, precipitationMm: 0),
    DailyForecast(date: "2026-02-16", high: -2, low: -8, symbol: "41", windSpeedAvg: 6.3, precipitationMm: 2.1),
    DailyForecast(date: "2026-02-17", high: 1, low: -3, symbol: "2", windSpeedAvg: 3.0, precipitationMm: 0),
    DailyForecast(date: "2026-02-18", high: 3, low: -1, symbol: "21", windSpeedAvg: 5.5, precipitationMm: 4.8),
    DailyForecast(date: "2026-02-19", high: -1, low: -6, symbol: "1", windSpeedAvg: 2.1, precipitationMm: 0),
]
