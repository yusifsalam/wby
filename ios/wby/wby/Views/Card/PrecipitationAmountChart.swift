import SwiftUI

/// One local day of hourly precipitation as bars on a light/moderate/heavy
/// axis, colored by rain, sleet or snow. Dragging sideways selects an hour.
struct PrecipitationAmountChart: View {
    let detail: DayDetail
    @Binding var selectedHour: HourlyForecast?

    @State private var scrubbing: Bool?

    private static let plotHeight: CGFloat = 150

    var body: some View {
        VStack(spacing: 6) {
            plot
                .frame(height: Self.plotHeight)
            HourAxis()
        }
    }

    private func xFraction(_ hour: HourlyForecast) -> Double {
        (Double(detail.localHour(of: hour.time)) + 0.5) / 24
    }

    private var plot: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let bands = PrecipitationIntensity.bands
            let barWidth = width / 24 * 0.6
            let now = Date()
            ZStack(alignment: .topLeading) {
                Path { path in
                    for i in 0...bands.count {
                        let y = height * (1 - CGFloat(i) / CGFloat(bands.count))
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                }
                .stroke(.primary.opacity(0.08), lineWidth: 1)

                ForEach(Array(bands.enumerated()), id: \.offset) { i, band in
                    Text(band.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .offset(y: height * (1 - CGFloat(i + 1) / CGFloat(bands.count)) + 4)
                }

                ForEach(detail.hours) { hour in
                    if let mm = hour.precipitation1h, mm > 0 {
                        let barHeight = max(height * PrecipitationIntensity.fraction(mm), 3)
                        let selected = selectedHour?.time == hour.time
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2, style: .continuous)
                            .fill(PrecipitationKind.of(hour).color)
                            .frame(width: barWidth, height: barHeight)
                            .position(x: xFraction(hour) * width, y: height - barHeight / 2)
                            .opacity(selectedHour == nil
                                ? (hour.time.addingTimeInterval(3600) <= now ? 0.4 : 1)
                                : (selected ? 1 : 0.4))
                    }
                }

                if let fraction = detail.nowFraction, selectedHour == nil {
                    Rectangle()
                        .fill(.primary.opacity(0.3))
                        .frame(width: 1, height: height)
                        .position(x: CGFloat(fraction) * width, y: height / 2)
                }
                if let selectedHour {
                    Rectangle()
                        .fill(.primary.opacity(0.6))
                        .frame(width: 1.5, height: height)
                        .position(x: xFraction(selectedHour) * width, y: height / 2)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(scrubGesture(width: width))
        }
    }

    private func scrubGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if scrubbing == nil {
                    scrubbing = abs(value.translation.width) > abs(value.translation.height)
                }
                guard scrubbing == true else { return }
                let fraction = Double(min(max(value.location.x / max(width, 1), 0), 1))
                let hour = detail.hours.min { abs(xFraction($0) - fraction) < abs(xFraction($1) - fraction) }
                if hour?.time != selectedHour?.time {
                    selectedHour = hour
                }
            }
            .onEnded { _ in
                scrubbing = nil
                selectedHour = nil
            }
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
