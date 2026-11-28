import Charts
import SwiftUI

/// Hourly chance of precipitation for one local day on a fixed 0–100% axis.
struct PrecipitationChanceChart: View {
    let detail: DayDetail

    private static let ticks: [Double] = [0, 20, 40, 60, 80, 100]

    private struct Bar: Identifiable {
        let id: Int
        let x: Double
        let pop: Double
        let isPast: Bool
    }

    private var bars: [Bar] {
        let now = Date()
        return detail.hours.enumerated().compactMap { i, hour in
            guard let pop = hour.pop, pop > 0 else { return nil }
            return Bar(
                id: i,
                x: Double(detail.localHour(of: hour.time)) + 0.5,
                pop: max(min(pop, 100), 2),
                isPast: hour.time.addingTimeInterval(3600) <= now
            )
        }
    }

    var body: some View {
        Chart {
            ForEach(bars) { bar in
                RectangleMark(
                    xStart: .value("Start", bar.x - 0.35),
                    xEnd: .value("End", bar.x + 0.35),
                    yStart: .value("Base", 0),
                    yEnd: .value("Chance", bar.pop)
                )
                .foregroundStyle(Color.cyan)
                .cornerRadius(2, style: .continuous)
                .opacity(bar.isPast ? 0.35 : 1)
            }
            if let now = detail.nowFraction {
                RuleMark(x: .value("Now", now * 24))
                    .foregroundStyle(.primary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...100)
        .chartXAxis { HourAxis.marks }
        .chartYAxis {
            AxisMarks(position: .trailing, values: Self.ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text("\(Int(percent))%")
                    }
                }
            }
        }
        .frame(height: 140)
    }
}

#Preview {
    let detail = DayDetail.build(
        days: [PreviewData.makeDaily()[0]],
        hours: PreviewData.makeFullDay(),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )[0]
    PrecipitationChanceChart(detail: detail)
        .weatherCard()
        .padding()
}
