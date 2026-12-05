import Charts
import SwiftUI

/// The R-index of one magnetometer station over the last day, in 5-min bars
/// colored by FMI's thresholds: yellow from the lower (aurora possible), red
/// from the upper (aurora likely).
struct AuroraRIndexChart: View {
    let history: AuroraResponse.History
    let timeZone: TimeZone

    private var lower: Double { history.station.lowerThreshold }
    private var upper: Double { history.station.upperThreshold }

    private func color(_ r: Double) -> Color {
        if r >= upper { return .red }
        if r >= lower { return .yellow }
        return .white.opacity(0.55)
    }

    var body: some View {
        let top = max(lower * 1.5, (history.values.map(\.r).max() ?? 0) * 1.1)
        let end = history.values.last?.time ?? .now
        Chart {
            ForEach(history.values) { value in
                BarMark(
                    x: .value("Time", value.time, unit: .minute),
                    y: .value("R", value.r),
                    width: .ratio(0.9)
                )
                .foregroundStyle(color(value.r))
            }
            RuleMark(y: .value("Aurora possible", lower))
                .foregroundStyle(.yellow.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            if upper <= top {
                RuleMark(y: .value("Aurora likely", upper))
                    .foregroundStyle(.red.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYScale(domain: 0...top)
        .chartXScale(domain: end.addingTimeInterval(-24 * 3600)...end)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted)))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing)
        }
        .environment(\.timeZone, timeZone)
        .accessibilityLabel("Magnetic activity at \(history.station.name) over the last 24 hours")
    }
}

#Preview {
    let now = Date()
    let values: [AuroraResponse.HistoryValue] = (0..<288).map { i in
        let wave: Double = 60 * sin(Double(i) / 30)
        return AuroraResponse.HistoryValue(time: now.addingTimeInterval(Double(i - 288) * 300), r: max(0, 20 + wave))
    }
    AuroraRIndexChart(
        history: .init(
            station: .init(code: "HAN", name: "Hankasalmi", lowerThreshold: 63, upperThreshold: 140),
            values: values
        ),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )
    .frame(height: 180)
    .padding()
    .background(Color(red: 0.05, green: 0.12, blue: 0.3))
}
