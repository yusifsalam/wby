import Charts
import SwiftUI

struct NormalsTemperatureChart: View {
    struct Data {
        struct XLabel: Hashable {
            let index: Int
            let text: String
        }

        let highs: [Double]
        let lows: [Double]
        let avgs: [Double]
        let xLabels: [XLabel]
        let todayIndex: Int
        let currentTemp: Double?
        let todayWeatherHigh: Double?
        let todayWeatherLow: Double?

        var hasBand: Bool { highs.count == avgs.count && lows.count == avgs.count && !avgs.isEmpty }

        var tempMin: Double { (allTemps.min() ?? -10) - 2 }
        var tempMax: Double { (allTemps.max() ?? 30) + 2 }

        private var allTemps: [Double] {
            var all = avgs
            all.append(contentsOf: highs)
            all.append(contentsOf: lows)
            if let currentTemp { all.append(currentTemp) }
            if let todayWeatherHigh { all.append(todayWeatherHigh) }
            if let todayWeatherLow { all.append(todayWeatherLow) }
            return all
        }

        static func dayLabels(count: Int) -> [XLabel] {
            let candidates = [1, 8, 15, 22, count]
            return Array(Set(candidates.filter { $0 >= 1 && $0 <= count })).sorted()
                .map { XLabel(index: $0 - 1, text: "\($0)") }
        }

        static func hourLabels() -> [XLabel] {
            stride(from: 0, to: 24, by: 6).map { XLabel(index: $0, text: String(format: "%02d", $0)) }
        }
    }

    let data: Data

    private static let overflow = AnnotationOverflowResolution(x: .fit(to: .chart), y: .fit(to: .chart))

    var body: some View {
        let count = data.avgs.count
        let today = data.todayIndex >= 0 && data.todayIndex < count ? data.todayIndex : nil
        let labelsTrail = today.map { Double($0) < Double(count) * 0.65 } ?? true
        let labels = data.xLabels.filter { $0.index >= 0 && $0.index < count }

        Chart {
            if data.hasBand {
                ForEach(0..<count, id: \.self) { i in
                    AreaMark(
                        x: .value("Day", Double(i)),
                        yStart: .value("Low", data.lows[i]),
                        yEnd: .value("High", data.highs[i])
                    )
                    .foregroundStyle(.blue.opacity(0.15))
                }
            }
            ForEach(0..<count, id: \.self) { i in
                LineMark(x: .value("Day", Double(i)), y: .value("Average", data.avgs[i]))
                    .foregroundStyle(.blue.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let today {
                todayMarks(today, labelsTrail: labelsTrail)
            }
        }
        .chartXScale(domain: -0.5...(Double(max(count, 1)) - 0.5))
        .chartYScale(domain: data.tempMin...data.tempMax)
        .chartXAxis {
            AxisMarks(values: labels.map { Double($0.index) }) { value in
                AxisValueLabel(anchor: .top) {
                    if let x = value.as(Double.self), let label = labels.first(where: { Double($0.index) == x }) {
                        Text(label.text)
                            .font(.system(size: 9))
                            .foregroundStyle(label.index == data.todayIndex ? .primary : .tertiary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yAxisTicks(min: data.tempMin, max: data.tempMax)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let tick = value.as(Double.self) {
                        Text("\(tick.displayText())°")
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .frame(height: 144)
    }

    @ChartContentBuilder
    private func todayMarks(_ today: Int, labelsTrail: Bool) -> some ChartContent {
        let x = Double(today)
        if data.hasBand {
            RuleMark(x: .value("Today", x), yStart: .value("Low", data.lows[today]), yEnd: .value("High", data.highs[today]))
                .foregroundStyle(.primary.opacity(0.3))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        PointMark(x: .value("Today", x), y: .value("Average", data.avgs[today]))
            .symbolSize(28)
            .foregroundStyle(.blue)
        if let currentTemp = data.currentTemp {
            PointMark(x: .value("Today", x), y: .value("Now", currentTemp))
                .symbolSize(38)
                .foregroundStyle(.orange)
                .annotation(position: labelsTrail ? .topLeading : .topTrailing, spacing: 2, overflowResolution: Self.overflow) {
                    Text("Now \(currentTemp.displayText(decimals: 1))°")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.orange.opacity(0.95))
                }
        }
        if let high = data.todayWeatherHigh, let low = data.todayWeatherLow {
            PointMark(x: .value("Today", x), y: .value("Forecast high", high))
                .symbol {
                    Image(systemName: "triangle.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.red.opacity(0.9))
                }
                .annotation(position: labelsTrail ? .topTrailing : .topLeading, spacing: 2, overflowResolution: Self.overflow) {
                    Text("H \(high.displayText())°")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.red.opacity(0.9))
                }
            PointMark(x: .value("Today", x), y: .value("Forecast low", low))
                .symbol {
                    Image(systemName: "triangle.fill")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(180))
                        .foregroundStyle(.indigo.opacity(0.9))
                }
                .annotation(position: labelsTrail ? .bottomTrailing : .bottomLeading, spacing: 2, overflowResolution: Self.overflow) {
                    Text("L \(low.displayText())°")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.indigo.opacity(0.9))
                }
        }
    }

    private func yAxisTicks(min: Double, max maxValue: Double) -> [Double] {
        let minTick = floor(min)
        let maxTick = ceil(maxValue)
        let range = maxTick - minTick
        if range <= 0 { return [minTick] }

        let targetTickCount = 6.0
        let rawStep = range / Swift.max(targetTickCount - 1, 1)
        let step = ChartScale.niceStep(rawStep)

        let start = ceil(minTick / step) * step
        let end = floor(maxTick / step) * step

        var ticks: [Double] = []
        if start <= end {
            var current = start
            while current <= end + step * 0.5 {
                ticks.append(current)
                current += step
            }
        } else {
            ticks = [minTick, maxTick]
        }
        return ticks
    }
}
