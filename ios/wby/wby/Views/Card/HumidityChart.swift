import Charts
import SwiftUI

/// Hourly relative humidity over one local day on a fixed 0–100% axis, filled
/// with a green-to-purple gradient tied to the axis. On today, the hours before
/// now are dimmed with a dashed line and a dot marks now. Dragging selects an hour.
struct HumidityChart: View {
    let detail: DayDetail
    @Binding var selectedHour: HourlyForecast?

    @State private var selectedX: Double?

    static let gradient = LinearGradient(
        stops: [
            .init(color: Color(red: 0.30, green: 0.72, blue: 0.38), location: 0),
            .init(color: Color(red: 0.24, green: 0.68, blue: 0.70), location: 0.3),
            .init(color: Color(red: 0.26, green: 0.52, blue: 0.90), location: 0.6),
            .init(color: Color(red: 0.46, green: 0.44, blue: 0.96), location: 0.85),
            .init(color: Color(red: 0.62, green: 0.40, blue: 0.94), location: 1),
        ],
        startPoint: .bottom,
        endPoint: .top
    )

    private struct Sample: Identifiable {
        let hour: HourlyForecast?
        let x: Double
        let humidity: Double

        var id: Double { x }
    }

    private var samples: [Sample] {
        detail.hours.compactMap { hour in
            hour.humidity.map {
                Sample(hour: hour, x: Double(detail.localHour(of: hour.time)) + 0.5, humidity: min(max($0, 0), 100))
            }
        }
    }

    /// The humidity at `x`, interpolated linearly between the neighboring hours.
    private static func value(at x: Double, in samples: [Sample]) -> Double? {
        guard let after = samples.firstIndex(where: { $0.x >= x }) else { return samples.last?.humidity }
        guard after > 0 else { return samples[after].humidity }
        let a = samples[after - 1]
        let b = samples[after]
        return a.humidity + (b.humidity - a.humidity) * (x - a.x) / (b.x - a.x)
    }

    var body: some View {
        let samples = samples
        let nowX = detail.nowFraction.map { $0 * 24 }
        let nowValue = nowX.flatMap { Self.value(at: $0, in: samples) }
        let split = nowX.flatMap { x in nowValue.map { Sample(hour: nil, x: x, humidity: $0) } }
        let past = split.map { split in samples.filter { $0.x < split.x } + [split] } ?? []
        let future = split.map { split in [split] + samples.filter { $0.x > split.x } } ?? samples

        Chart {
            if past.count > 1 {
                ForEach(past) { sample in
                    AreaMark(
                        x: .value("Hour", sample.x),
                        yStart: .value("Base", 0),
                        yEnd: .value("Humidity", sample.humidity),
                        series: .value("Part", "past")
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Self.gradient)
                    .alignsMarkStylesWithPlotArea()
                    .opacity(0.35)
                }
                ForEach(past) { sample in
                    LineMark(x: .value("Hour", sample.x), y: .value("Humidity", sample.humidity), series: .value("Part", "past line"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Self.gradient)
                        .alignsMarkStylesWithPlotArea()
                        .opacity(0.7)
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, dash: [5, 7]))
                }
            }
            if future.count > 1 {
                ForEach(future) { sample in
                    AreaMark(
                        x: .value("Hour", sample.x),
                        yStart: .value("Base", 0),
                        yEnd: .value("Humidity", sample.humidity),
                        series: .value("Part", "future")
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Self.gradient)
                    .alignsMarkStylesWithPlotArea()
                    .opacity(0.85)
                }
                ForEach(future) { sample in
                    LineMark(x: .value("Hour", sample.x), y: .value("Humidity", sample.humidity), series: .value("Part", "future line"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Self.gradient)
                        .alignsMarkStylesWithPlotArea()
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
            }
            if let selected = samples.first(where: { $0.hour?.time == selectedHour?.time }) {
                RuleMark(x: .value("Selected", selected.x))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Selected", selected.x), y: .value("Humidity", selected.humidity))
                    .symbolSize(100)
                    .foregroundStyle(.white)
            } else if let split {
                PointMark(x: .value("Now", split.x), y: .value("Humidity", split.humidity))
                    .symbolSize(50)
                    .foregroundStyle(.white)
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: [0.5, 6.5, 12.5, 18.5]) { value in
                AxisValueLabel {
                    if let x = value.as(Double.self) {
                        Text(String(format: "%02d", Int(x)))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 20, 40, 60, 80, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text("\(Int(percent))%")
                    }
                }
            }
        }
        .chartXSelection(value: $selectedX)
        .onChange(of: selectedX) {
            guard let selectedX else {
                selectedHour = nil
                return
            }
            let nearest = samples.min { abs($0.x - selectedX) < abs($1.x - selectedX) }
            if nearest?.hour?.time != selectedHour?.time {
                selectedHour = nearest?.hour
            }
        }
        .frame(height: 200)
    }
}

#Preview {
    @Previewable @State var selected: HourlyForecast?
    let detail = DayDetail.build(
        days: [PreviewData.makeDaily()[0]],
        hours: PreviewData.makeFullDay(),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )[0]
    HumidityChart(detail: detail, selectedHour: $selected)
        .padding()
}
