import Charts
import SwiftUI

/// The forecast air quality index hour by hour, each bar in its level's
/// color.
struct AirQualityForecastChart: View {
    let hours: [AirQualityResponse.Hour]
    let timeZone: TimeZone
    var marksDays = true

    var body: some View {
        Chart(hours) { hour in
            BarMark(
                x: .value("Time", hour.time, unit: .hour),
                y: .value("Index", hour.index),
                width: .ratio(0.9)
            )
            .foregroundStyle(hour.level.color)
        }
        .chartYScale(domain: 0...5)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [1, 2, 3, 4, 5])
        }
        .chartXAxis {
            if marksDays {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            } else {
                AxisMarks(values: .stride(by: .hour, count: 12)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted)))
                }
            }
        }
        .environment(\.timeZone, timeZone)
        .accessibilityLabel("Forecast air quality index, hour by hour")
    }
}

#Preview {
    AirQualityForecastChart(
        hours: AirQualityResponse.preview().hourly,
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )
    .frame(height: 180)
    .padding()
    .background(Color(red: 0.05, green: 0.12, blue: 0.3))
}
