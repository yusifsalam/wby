import Charts
import SwiftUI

/// One line of a `DayLineChart`.
struct DayChartSeries {
    let value: (HourlyForecast) -> Double?
    let stroke: AnyShapeStyle
    var lineWidth: CGFloat = 4
    var fill: AnyShapeStyle?
    var dashesPast = true
    var marksExtremes = false
    var tracksSelection = false
}

/// Hourly series for one local day over a full 00–24 axis, with a marker per
/// even hour along the top. On today, lines are dashed and dimmed before now
/// and a dot marks the current value. Dragging sideways selects an hour.
struct DayLineChart<HourMarker: View>: View {
    let detail: DayDetail
    let series: [DayChartSeries]
    let scale: ChartScale
    let axisLabel: (Double) -> String
    @Binding var selectedHour: HourlyForecast?
    let hourMarker: (HourlyForecast) -> HourMarker

    @State private var selectedX: Double?

    init(
        detail: DayDetail,
        series: [DayChartSeries],
        scale: ChartScale,
        axisLabel: @escaping (Double) -> String,
        selectedHour: Binding<HourlyForecast?>,
        @ViewBuilder hourMarker: @escaping (HourlyForecast) -> HourMarker
    ) {
        self.detail = detail
        self.series = series
        self.scale = scale
        self.axisLabel = axisLabel
        self._selectedHour = selectedHour
        self.hourMarker = hourMarker
    }

    private struct Point: Identifiable {
        let id: Int
        let x: Double
        let value: Double
    }

    private func hourX(_ hour: HourlyForecast) -> Double {
        Double(detail.localHour(of: hour.time)) + 0.5
    }

    private func points(_ series: DayChartSeries) -> [Point] {
        detail.hours.enumerated().compactMap { i, hour in
            series.value(hour).map { Point(id: i, x: hourX(hour), value: $0) }
        }
    }

    private static func interpolate(_ points: [Point], at x: Double) -> Double? {
        guard let first = points.first, let last = points.last else { return nil }
        if x <= first.x { return first.value }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.x {
            let t = b.x > a.x ? (x - a.x) / (b.x - a.x) : 1
            return a.value + (b.value - a.value) * t
        }
        return last.value
    }

    /// The points before and after `x`, each ending at the interpolated value at `x`.
    private static func split(_ points: [Point], at x: Double?) -> (past: [Point], future: [Point]) {
        guard let x, let first = points.first, let last = points.last else { return ([], points) }
        if x <= first.x { return ([], points) }
        if x >= last.x { return (points, []) }
        let pivot = Point(id: -1, x: x, value: interpolate(points, at: x) ?? first.value)
        return (points.filter { $0.x < x } + [pivot], [pivot] + points.filter { $0.x > x })
    }

    private func isPast(_ hour: HourlyForecast) -> Bool {
        hour.time.addingTimeInterval(3600) <= Date()
    }

    var body: some View {
        let nowX = detail.nowFraction.map { $0 * 24 }
        let tracked = series.first { $0.tracksSelection }
        let markerHours = detail.hours.filter { detail.localHour(of: $0.time) % 2 == 0 }

        Chart {
            ForEach(series.indices, id: \.self) { i in
                seriesContent(series[i], index: i, nowX: nowX)
            }
            if let nowX {
                RuleMark(x: .value("Now", nowX))
                    .foregroundStyle(.primary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                if selectedHour == nil, let tracked, let value = Self.interpolate(points(tracked), at: nowX) {
                    PointMark(x: .value("Hour", nowX), y: .value("Value", value))
                        .symbol { Self.marker }
                }
            }
            ForEach(series.indices.filter { series[$0].marksExtremes }, id: \.self) { i in
                extremes(points(series[i]))
            }
            if let selectedHour {
                RuleMark(x: .value("Selected", hourX(selectedHour)))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                if let value = tracked?.value(selectedHour) {
                    PointMark(x: .value("Selected", hourX(selectedHour)), y: .value("Value", value))
                        .symbol { Self.marker }
                }
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: scale.min...scale.max)
        .chartXAxis {
            AxisMarks(position: .top, values: markerHours.map(hourX)) { value in
                AxisValueLabel(anchor: .bottom, collisionResolution: .disabled) {
                    if let x = value.as(Double.self), let hour = markerHours.first(where: { hourX($0) == x }) {
                        hourMarker(hour)
                            .opacity(isPast(hour) ? 0.4 : 1)
                    }
                }
            }
            HourAxis.marks
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: scale.ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let tick = value.as(Double.self) {
                        Text(axisLabel(tick))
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
            let nearest = detail.hours.min { abs(hourX($0) - selectedX) < abs(hourX($1) - selectedX) }
            if nearest?.time != selectedHour?.time {
                selectedHour = nearest
            }
        }
        .frame(height: 224)
    }

    @ChartContentBuilder
    private func seriesContent(_ series: DayChartSeries, index: Int, nowX: Double?) -> some ChartContent {
        let points = points(series)
        let parts = Self.split(points, at: nowX)
        let solid = StrokeStyle(lineWidth: series.lineWidth, lineCap: .round, lineJoin: .round)
        let dashed = StrokeStyle(lineWidth: series.lineWidth, lineCap: .round, lineJoin: .round, dash: [series.lineWidth + 1, series.lineWidth + 3])

        if let fill = series.fill {
            ForEach(parts.past) { point in
                AreaMark(
                    x: .value("Hour", point.x),
                    yStart: .value("Base", scale.min),
                    yEnd: .value("Value", point.value),
                    series: .value("Series", "\(index) past area")
                )
                .foregroundStyle(fill)
                .alignsMarkStylesWithPlotArea()
                .opacity(0.45)
            }
            ForEach(parts.future) { point in
                AreaMark(
                    x: .value("Hour", point.x),
                    yStart: .value("Base", scale.min),
                    yEnd: .value("Value", point.value),
                    series: .value("Series", "\(index) future area")
                )
                .foregroundStyle(fill)
                .alignsMarkStylesWithPlotArea()
            }
        }
        if series.dashesPast {
            ForEach(parts.past) { point in
                LineMark(x: .value("Hour", point.x), y: .value("Value", point.value), series: .value("Series", "\(index) past"))
                    .foregroundStyle(series.stroke)
                    .alignsMarkStylesWithPlotArea()
                    .lineStyle(dashed)
                    .opacity(0.6)
            }
            ForEach(parts.future) { point in
                LineMark(x: .value("Hour", point.x), y: .value("Value", point.value), series: .value("Series", "\(index) future"))
                    .foregroundStyle(series.stroke)
                    .alignsMarkStylesWithPlotArea()
                    .lineStyle(solid)
            }
        } else {
            ForEach(points) { point in
                LineMark(x: .value("Hour", point.x), y: .value("Value", point.value), series: .value("Series", "\(index)"))
                    .foregroundStyle(series.stroke)
                    .alignsMarkStylesWithPlotArea()
                    .lineStyle(solid)
            }
        }
    }

    @ChartContentBuilder
    private func extremes(_ points: [Point]) -> some ChartContent {
        if let high = points.max(by: { $0.value < $1.value }),
           let low = points.min(by: { $0.value < $1.value }),
           high.value - low.value >= 1 {
            extremeMark(high, label: "H", position: .top)
            extremeMark(low, label: "L", position: .bottom)
        }
    }

    private func extremeMark(_ point: Point, label: String, position: AnnotationPosition) -> some ChartContent {
        PointMark(x: .value("Hour", point.x), y: .value("Value", point.value))
            .symbolSize(14)
            .foregroundStyle(.black.opacity(0.45))
            .annotation(position: position, spacing: 3) {
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
    }

    private static var marker: some View {
        Circle()
            .fill(.white)
            .frame(width: 10, height: 10)
            .overlay { Circle().stroke(.black.opacity(0.25), lineWidth: 1) }
    }
}

#Preview {
    @Previewable @State var selected: HourlyForecast?
    let detail = DayDetail.build(
        days: [PreviewData.makeDaily()[0]],
        hours: PreviewData.makeFullDay(),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )[0]
    DayLineChart(
        detail: detail,
        series: [DayChartSeries(value: \.temperature, stroke: AnyShapeStyle(.orange), marksExtremes: true, tracksSelection: true)],
        scale: ChartScale.covering(-5, 10, divisions: 5),
        axisLabel: { "\($0.displayText())°" },
        selectedHour: $selected
    ) { _ in
        Image(systemName: "circle.fill")
            .font(.system(size: 6))
    }
    .padding()
}
