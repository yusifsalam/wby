import Charts
import SwiftUI

/// Temperature and feels-like curves over a precipitation histogram for one
/// local day. The hour axis is always the full day, so today shows elapsed
/// hours as empty space and every day lines up the same way.
struct DayDetailChart: View {
    let detail: DayDetail

    private static let hourTicks = stride(from: 0, to: 24, by: 3).map { Double($0) + 0.5 }
    private static let labelWidth: CGFloat = 30

    private struct Sample: Identifiable {
        let id: Int
        let x: Double
        let temperature: Double?
        let feelsLike: Double?
        let precipitation: Double
    }

    private var samples: [Sample] {
        detail.hours.enumerated().map { i, hour in
            Sample(
                id: i,
                x: Double(detail.localHour(of: hour.time)) + 0.5,
                temperature: hour.temperature,
                feelsLike: hour.feelsLike,
                precipitation: hour.precipitation1h ?? 0
            )
        }
    }

    var body: some View {
        let samples = samples
        VStack(alignment: .leading, spacing: 8) {
            if let temperatureScale = temperatureScale(samples) {
                Text("Temperature")
                    .font(.subheadline)
                    .fontWeight(.medium)
                temperatureChart(samples, scale: temperatureScale)
                    .frame(height: 166)
                    .padding(.bottom, 8)
            }

            Text("Precipitation")
                .font(.subheadline)
                .fontWeight(.medium)
            precipitationChart(samples, scale: precipitationScale(samples))
                .frame(height: 100)
        }
    }

    // MARK: - Scales

    private func temperatureScale(_ samples: [Sample]) -> ChartScale? {
        let temps = samples.compactMap(\.temperature)
        guard temps.count >= 2 else { return nil }
        let values = temps + samples.compactMap(\.feelsLike)
        let min = floor(values.min()!) - 1
        let max = ceil(values.max()!) + 1
        let step = ChartScale.niceStep((max - min) / 4)
        return ChartScale(min: min, max: max, ticks: ChartScale.ticks(from: min, to: max, step: step))
    }

    /// Always renders, so a dry day reads as an empty 0–1 mm plot.
    private func precipitationScale(_ samples: [Sample]) -> ChartScale {
        let peak = samples.map(\.precipitation).max() ?? 0
        let step = ChartScale.niceStep(Swift.max(peak, 1) / 2)
        let max = Swift.max(1, ceil(peak / step) * step)
        return ChartScale(min: 0, max: max, ticks: ChartScale.ticks(from: step, to: max, step: step))
    }

    // MARK: - Charts

    private func temperatureChart(_ samples: [Sample], scale: ChartScale) -> some View {
        Chart {
            ForEach(samples.filter { $0.feelsLike != nil }) { sample in
                LineMark(x: .value("Hour", sample.x), y: .value("Temperature", sample.feelsLike ?? 0))
                    .foregroundStyle(by: .value("Series", "Feels like"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
            ForEach(samples.filter { $0.temperature != nil }) { sample in
                LineMark(x: .value("Hour", sample.x), y: .value("Temperature", sample.temperature ?? 0))
                    .foregroundStyle(by: .value("Series", "Temperature"))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
            nowMark
        }
        .chartForegroundStyleScale(["Temperature": Color.orange, "Feels like": Color.blue.opacity(0.8)])
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXScale(domain: 0...24)
        .chartYScale(domain: scale.min...scale.max)
        .chartXAxis(.hidden)
        .chartYAxis { valueAxis(scale.ticks) { "\($0.displayText())°" } }
    }

    private func precipitationChart(_ samples: [Sample], scale: ChartScale) -> some View {
        Chart {
            ForEach(samples.filter { $0.precipitation > 0 }) { sample in
                RectangleMark(
                    xStart: .value("Start", sample.x - 0.35),
                    xEnd: .value("End", sample.x + 0.35),
                    yStart: .value("Base", 0),
                    yEnd: .value("Precipitation", Swift.max(sample.precipitation, scale.max / 40))
                )
                .foregroundStyle(.blue.opacity(0.85))
                .cornerRadius(2, style: .continuous)
            }
            nowMark
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: scale.min...scale.max)
        .chartXAxis {
            AxisMarks(values: Self.hourTicks) { value in
                AxisValueLabel(anchor: .top) {
                    if let x = value.as(Double.self) {
                        let hour = Int(x)
                        Text(String(format: "%02d", hour))
                            .font(.system(size: 9))
                            .foregroundStyle(hour % 6 == 0 ? .secondary : .tertiary)
                    }
                }
            }
        }
        .chartYAxis { valueAxis(scale.ticks) { DayDetail.formatPrecip($0) } }
    }

    @ChartContentBuilder
    private var nowMark: some ChartContent {
        if let fraction = detail.nowFraction {
            RuleMark(x: .value("Now", fraction * 24))
                .foregroundStyle(.primary.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }

    /// Fixed-width labels so both charts' plot areas line up.
    private func valueAxis(_ ticks: [Double], format: @escaping (Double) -> String) -> some AxisContent {
        AxisMarks(position: .trailing, values: ticks) { value in
            AxisGridLine()
            AxisValueLabel {
                if let tick = value.as(Double.self) {
                    Text(format(tick))
                        .foregroundStyle(.tertiary)
                        .frame(width: Self.labelWidth, alignment: .leading)
                }
            }
        }
    }
}

#Preview {
    let detail = DayDetail.build(
        days: [PreviewData.makeDaily()[0]],
        hours: PreviewData.makeFullDay(),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )[0]
    DayDetailChart(detail: detail)
        .weatherCard()
        .padding()
}
