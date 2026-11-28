import Charts
import SwiftUI

/// The hourly UV index as a histogram per local day, with a day strip for
/// switching days. FMI's UV forecast covers today and tomorrow only.
struct UVIndexDetailView: View {
    let details: [DayDetail]
    let points: [UVPoint]
    let timeZone: TimeZone

    @State private var selection: String

    init(details: [DayDetail], points: [UVPoint], timeZone: TimeZone) {
        self.details = details
        self.points = points
        self.timeZone = timeZone
        self._selection = State(initialValue: DayDetail.initialSelection(in: details))
    }

    var body: some View {
        DaySheetContainer(
            details: details,
            isLoadingHours: false,
            selection: $selection,
            isAvailable: { !dayPoints($0).isEmpty },
            unavailableMessage: "FMI's UV forecast covers only today and tomorrow."
        ) { detail in
            VStack(alignment: .leading, spacing: 12) {
                headline(detail)
                chart(bars(detail))
            }
            if let summary = summary(detail) {
                DetailSection(title: "Daily Summary") {
                    Text(summary)
                        .font(.subheadline)
                }
            }
            DetailSection(title: "About the UV Index") {
                Text("The UV index measures the strength of the sun's ultraviolet radiation on the World Health Organization's scale. From 3 (Moderate) up, the WHO recommends shade around midday, covering clothing, a hat, and sunscreen. In Finland it seldom goes above 6 and stays low from October to March. The forecast is FMI's; hours it doesn't cover count as 0.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("UV Index")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Day data

    private func dayPoints(_ detail: DayDetail) -> [UVPoint] {
        guard let date = detail.date else { return [] }
        return UVIndex.dayPoints(points, timeZone: timeZone, day: date)
    }

    private func bars(_ detail: DayDetail) -> [UVIndex.DayBar] {
        guard let date = detail.date else { return [] }
        return UVIndex.dayBars(points, timeZone: timeZone, day: date)
    }

    // MARK: - Headline

    private struct HeadlineValues {
        let value: Double
        let caption: String
        var time: String?
    }

    private func headline(_ detail: DayDetail) -> some View {
        let values = headlineValues(detail)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(Int(values.value.rounded()))")
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                Text(UVIndex.level(for: values.value))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let time = values.time {
                    Text(time)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Text(values.caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func headlineValues(_ detail: DayDetail) -> HeadlineValues {
        let day = dayPoints(detail)
        let peak = UVIndex.peak(day)
        guard detail.isToday else {
            guard let peak, peak.value >= 0.5 else {
                return HeadlineValues(value: peak?.value ?? 0, caption: "Low levels all day")
            }
            return HeadlineValues(
                value: peak.value,
                caption: "Peak, around \(Self.timeLabel(peak.time, timeZone: timeZone))"
            )
        }

        let now = Date()
        // Hours the forecast misses (the first local hours before FMI's 00:00
        // UTC start) count as 0, like the bars.
        let current = bars(detail).first { $0.current }?.uv ?? 0
        let remaining = day.filter { $0.time >= now.addingTimeInterval(-3600) }
        let outlook: String
        if let remainingPeak = UVIndex.peak(remaining), remainingPeak.value > current {
            outlook = "Rising to \(Int(remainingPeak.value.rounded())) · \(UVIndex.level(for: remainingPeak.value)) at \(Self.timeLabel(remainingPeak.time, timeZone: timeZone))"
        } else if let peak, peak.value > 0 {
            outlook = current == 0 ? "Low levels for the rest of the day" : "Highest for the rest of the day"
        } else {
            outlook = "Low levels all day"
        }
        return HeadlineValues(
            value: current,
            caption: outlook,
            time: "Now, \(Self.timeLabel(now, timeZone: timeZone))"
        )
    }

    // MARK: - Summary

    private func summary(_ detail: DayDetail) -> String? {
        let day = dayPoints(detail).filter { $0.uv.isFinite }
        guard let peak = UVIndex.peak(day) else { return nil }
        guard peak.value >= 0.5 else {
            return "\(detail.summaryLead), the UV index stays at 0."
        }
        var text = "\(detail.summaryLead), the UV index peaks at \(Int(peak.value.rounded())) (\(UVIndex.level(for: peak.value).lowercased())) around \(Self.timeLabel(peak.time, timeZone: timeZone))."
        let protected = day.filter { $0.uv >= 3 }
        if let first = protected.first, let last = protected.last {
            text += " Use sun protection from \(Self.timeLabel(first.time, timeZone: timeZone)) to \(Self.timeLabel(last.time.addingTimeInterval(3600), timeZone: timeZone))."
        } else {
            text += " No sun protection is needed."
        }
        return text
    }

    // MARK: - Chart

    private var boundaries: [Double] {
        UVIndex.bands.map { min($0.limit, UVIndex.scaleMax) }
    }

    private func chart(_ bars: [UVIndex.DayBar]) -> some View {
        Chart {
            ForEach(boundaries.indices, id: \.self) { i in
                RuleMark(y: .value("Boundary", boundaries[i]))
                    .foregroundStyle(.primary.opacity(0.08))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(UVIndex.bands.indices, id: \.self) { i in
                let from = i == 0 ? 0 : boundaries[i - 1]
                let to = boundaries[i]
                RuleMark(y: .value("Band", from == to ? to : (from + to) / 2))
                    .foregroundStyle(.clear)
                    .annotation(position: .overlay, alignment: .leading) {
                        Text(UVIndex.bands[i].label)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
            }
            ForEach(bars) { bar in
                let x = Double(bar.hour) + 0.5
                if let uv = bar.uv {
                    RectangleMark(
                        xStart: .value("Start", x - 0.36),
                        xEnd: .value("End", x + 0.36),
                        yStart: .value("Base", 0),
                        yEnd: .value("UV", max(min(uv, UVIndex.scaleMax), UVIndex.scaleMax / 90))
                    )
                    .foregroundStyle(UVIndex.color(for: uv))
                    .cornerRadius(2, style: .continuous)
                    .opacity(bar.past ? 0.35 : 1)
                    .annotation(position: .top, spacing: 2) {
                        if uv >= 0.5 {
                            Text("\(Int(uv.rounded()))")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(bar.past ? .tertiary : .secondary)
                        }
                    }
                }
                if bar.current {
                    RuleMark(x: .value("Now", x))
                        .foregroundStyle(.primary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...UVIndex.scaleMax)
        .chartXAxis { HourAxis.marks }
        .chartYAxis {
            AxisMarks(position: .trailing, values: Array(0...Int(UVIndex.scaleMax))) { value in
                AxisValueLabel {
                    if let uv = value.as(Int.self) {
                        Text("\(uv)")
                            .foregroundStyle(uv == 0 || boundaries.contains(Double(uv)) ? .secondary : .quaternary)
                    }
                }
            }
        }
        .frame(height: 200)
    }

    private static func timeLabel(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = timeFormatter
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()
}

#Preview {
    NavigationStack {
        UVIndexDetailView(
            details: DayDetail.build(days: PreviewData.makeDaily(), hours: [], timeZone: TimeZone(identifier: "Europe/Helsinki")!),
            points: PreviewData.makeUVForecast(),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
    }
}
