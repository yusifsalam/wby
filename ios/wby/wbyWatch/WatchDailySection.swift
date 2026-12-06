import SwiftUI

struct WatchDailySection: View {
    let entry: WeatherEntry

    private static let dayCount = 10

    var body: some View {
        let days = entry.upcomingDays(Self.dayCount)
        let lows = days.compactMap(\.low)
        let highs = days.compactMap(\.high)
        if let overallLow = (lows + highs).min(), let overallHigh = (lows + highs).max() {
            WatchSection(title: "\(days.count)-DAY FORECAST", symbolName: "calendar") {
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
                }
            }
        }
    }
}

#Preview {
    ScrollView {
        WatchDailySection(entry: .sample)
    }
}
