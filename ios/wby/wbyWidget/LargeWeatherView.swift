import SwiftUI
import WidgetKit

struct LargeWeatherView: View {
    let entry: WeatherEntry

    var body: some View {
        let days = entry.upcomingDays(5)
        ViewThatFits(in: .vertical) {
            content(days: days)
            content(days: Array(days.prefix(4)))
            content(days: Array(days.prefix(3)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func content(days: [DailyForecast]) -> some View {
        let overallLow = days.compactMap(\.low).min() ?? 0
        let overallHigh = days.compactMap(\.high).max() ?? 0
        return VStack(spacing: 10) {
            WidgetHeaderView(entry: entry)
            if let warning = entry.topWarning {
                WidgetWarningLine(warning: warning, entry: entry)
            }
            WidgetHourlyStrip(entry: entry)
            Divider()
            VStack(spacing: 0) {
                ForEach(days) { day in
                    DailyForecastCard(
                        forecast: day,
                        overallLow: overallLow,
                        overallHigh: overallHigh,
                        timeZone: entry.timeZone,
                        today: entry.date,
                        rowPadding: 6
                    )
                }
            }
        }
    }
}

#Preview(as: .systemLarge) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
