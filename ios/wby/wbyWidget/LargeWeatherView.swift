import SwiftUI
import WidgetKit

struct LargeWeatherView: View {
    let entry: WeatherEntry

    private var days: [DailyForecast] {
        Array(entry.weather?.dailyForecast.prefix(5) ?? [])
    }

    var body: some View {
        VStack(spacing: 10) {
            WidgetHeaderView(entry: entry)
            WidgetHourlyStrip(entry: entry)
            Divider()
            VStack(spacing: 0) {
                ForEach(days) { day in
                    DailyForecastCard(
                        forecast: day,
                        overallLow: overallLow,
                        overallHigh: overallHigh,
                        timeZone: entry.timeZone,
                        rowPadding: 6
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var overallLow: Double {
        days.compactMap(\.low).min() ?? 0
    }

    private var overallHigh: Double {
        days.compactMap(\.high).max() ?? 0
    }
}

#Preview(as: .systemLarge) {
    WeatherWidget()
} timeline: {
    WeatherEntry.sample
}
