import Charts
import SwiftUI

/// One local day of hourly precipitation as bars on a light/moderate/heavy
/// axis, colored by rain, sleet or snow. Dragging sideways selects an hour.
struct PrecipitationAmountChart: View {
    let detail: DayDetail
    @Binding var selectedHour: HourlyForecast?

    @State private var selectedX: Double?

    private struct Bar: Identifiable {
        let hour: HourlyForecast
        let x: Double
        let fraction: Double
        let color: Color
        let isPast: Bool

        var id: Date { hour.time }
    }

    private func hourX(_ hour: HourlyForecast) -> Double {
        Double(detail.localHour(of: hour.time)) + 0.5
    }

    private var bars: [Bar] {
        let now = Date()
        return detail.hours.compactMap { hour in
            guard let mm = hour.precipitation1h, mm > 0 else { return nil }
            return Bar(
                hour: hour,
                x: hourX(hour),
                fraction: max(PrecipitationIntensity.fraction(mm), 0.02),
                color: PrecipitationKind.of(hour).color,
                isPast: hour.time.addingTimeInterval(3600) <= now
            )
        }
    }

    var body: some View {
        let bands = PrecipitationIntensity.bands
        Chart {
            RuleMark(y: .value("Band", 0.0))
                .foregroundStyle(.primary.opacity(0.08))
                .lineStyle(StrokeStyle(lineWidth: 1))
            ForEach(bands.indices, id: \.self) { i in
                RuleMark(y: .value("Band", Double(i + 1) / Double(bands.count)))
                    .foregroundStyle(.primary.opacity(0.08))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .bottom, alignment: .leading, spacing: 4) {
                        Text(bands[i].label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(bars) { bar in
                RectangleMark(
                    xStart: .value("Start", bar.x - 0.3),
                    xEnd: .value("End", bar.x + 0.3),
                    yStart: .value("Base", 0),
                    yEnd: .value("Amount", bar.fraction)
                )
                .foregroundStyle(bar.color)
                .cornerRadius(2, style: .continuous)
                .opacity(selectedHour == nil
                    ? (bar.isPast ? 0.4 : 1)
                    : (selectedHour?.time == bar.hour.time ? 1 : 0.4))
            }
            if let now = detail.nowFraction, selectedHour == nil {
                RuleMark(x: .value("Now", now * 24))
                    .foregroundStyle(.primary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let selectedHour {
                RuleMark(x: .value("Selected", hourX(selectedHour)))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...1)
        .chartXAxis { HourAxis.marks }
        .chartYAxis(.hidden)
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
        .frame(height: 170)
    }
}

#Preview {
    @Previewable @State var selected: HourlyForecast?
    let detail = DayDetail.build(
        days: [PreviewData.makeDaily()[0]],
        hours: PreviewData.makeFullDay(),
        timeZone: TimeZone(identifier: "Europe/Helsinki")!
    )[0]
    PrecipitationAmountChart(detail: detail, selectedHour: $selected)
        .padding()
}
