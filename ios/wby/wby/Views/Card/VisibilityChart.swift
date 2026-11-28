import Charts
import SwiftUI

/// Hourly visibility in km over one local day, as a smooth line with a soft
/// fill, capped at 50 km. On today, hours before now are dashed and a rule marks now.
/// Dragging selects an hour.
struct VisibilityChart: View {
    let detail: DayDetail
    let visibility: (HourlyForecast) -> Double?
    @Binding var selectedHour: HourlyForecast?

    @State private var selectedX: Double?

    private static let maxKm = 50.0

    private struct Sample: Identifiable {
        let hour: HourlyForecast
        let x: Double
        let km: Double
        let isPast: Bool

        var id: Date { hour.time }
    }

    private var samples: [Sample] {
        let now = Date()
        return detail.hours.compactMap { hour in
            visibility(hour).map {
                Sample(
                    hour: hour,
                    x: Double(detail.localHour(of: hour.time)) + 0.5,
                    km: min($0 / 1000, Self.maxKm),
                    isPast: hour.time.addingTimeInterval(3600) <= now
                )
            }
        }
    }

    var body: some View {
        let samples = samples
        let scale = ChartScale.fromZero(to: samples.map(\.km).max() ?? 10, divisions: 5)
        let firstFuture = samples.firstIndex { !$0.isPast } ?? samples.endIndex
        let past = Array(samples[..<min(firstFuture + 1, samples.endIndex)])
        let future = Array(samples[firstFuture...])

        Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("Hour", sample.x), y: .value("Visibility", sample.km))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(
                        colors: [Color.white.opacity(0.3), Color.white.opacity(0.03)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
            }
            if past.count > 1 {
                ForEach(past) { sample in
                    LineMark(x: .value("Hour", sample.x), y: .value("Visibility", sample.km), series: .value("Part", "past"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, dash: [5, 7]))
                }
            }
            ForEach(future) { sample in
                LineMark(x: .value("Hour", sample.x), y: .value("Visibility", sample.km), series: .value("Part", "future"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.white)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let now = detail.nowFraction {
                RuleMark(x: .value("Now", now * 24))
                    .foregroundStyle(.primary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let selected = samples.first(where: { $0.hour.time == selectedHour?.time }) {
                RuleMark(x: .value("Selected", selected.x))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Selected", selected.x), y: .value("Visibility", selected.km))
                    .symbolSize(100)
                    .foregroundStyle(.white)
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: scale.min...scale.max)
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
            AxisMarks(position: .trailing, values: scale.ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let km = value.as(Double.self) {
                        Text(km == 0 ? "0 km" : "\(Int(km))")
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
            if nearest?.hour.time != selectedHour?.time {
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
    VisibilityChart(detail: detail, visibility: \.visibility, selectedHour: $selected)
        .padding()
}
