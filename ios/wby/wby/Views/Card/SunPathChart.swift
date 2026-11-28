import Charts
import CoreLocation
import SwiftUI

/// The sun's elevation across one local day, with the horizon, first and
/// last light, and the sun's position now when the day is today. Dragging
/// across the plot selects a moment.
struct SunPathChart: View {
    let day: Sun.Day
    let coordinate: CLLocationCoordinate2D
    let timeZone: TimeZone
    var now: Date?
    @Binding var selectedTime: Date?

    var body: some View {
        Curve(day: day, coordinate: coordinate, timeZone: timeZone, now: now.map(Self.wholeMinute))
            .chartOverlay { proxy in
                if let selectedTime {
                    SelectionMarker(
                        proxy: proxy,
                        time: selectedTime,
                        elevation: Sun.elevation(at: selectedTime, coordinate: coordinate)
                    )
                }
            }
            .modifier(MinuteSelection(start: day.start, length: Self.length(of: day), selectedTime: $selectedTime))
            .accessibilityHidden(true)
    }

    private static func wholeMinute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    private static func length(of day: Sun.Day) -> TimeInterval {
        max(day.end.timeIntervalSince(day.start), 1)
    }

    /// Turns a sideways drag into a whole minute of the day.
    private struct MinuteSelection: ViewModifier {
        let start: Date
        let length: TimeInterval
        @Binding var selectedTime: Date?

        @State private var rawSelection: Date?

        func body(content: Content) -> some View {
            content
                .chartXSelection(value: $rawSelection)
                .onChange(of: rawSelection) {
                    guard let rawSelection else {
                        selectedTime = nil
                        return
                    }
                    let offset = (rawSelection.timeIntervalSince(start) / 60).rounded() * 60
                    let time = start.addingTimeInterval(min(max(offset, 0), length - 60))
                    if time != selectedTime {
                        selectedTime = time
                    }
                }
        }
    }

    /// The selected moment as a rule and a dot over the plot.
    private struct SelectionMarker: View {
        let proxy: ChartProxy
        let time: Date
        let elevation: Double

        var body: some View {
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame,
                   let x = proxy.position(forX: time),
                   let y = proxy.position(forY: elevation) {
                    let plot = geometry[anchor]
                    Rectangle()
                        .fill(.blue.opacity(0.85))
                        .frame(width: 1.5, height: plot.height)
                        .position(x: plot.minX + x, y: plot.midY)
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .overlay { Circle().stroke(Color.black.opacity(0.7), lineWidth: 1.5) }
                        .position(x: plot.minX + x, y: plot.minY + y)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private struct Curve: View {
        let day: Sun.Day
        let coordinate: CLLocationCoordinate2D
        let timeZone: TimeZone
        let now: Date?

        private struct Sample: Identifiable {
            let time: Date
            let elevation: Double

            var id: Date { time }
        }

        /// A stretch of the curve on one side of the horizon, ending on its crossings.
        private struct Segment: Identifiable {
            let id: Int
            let isDay: Bool
            let samples: [Sample]
        }

        var body: some View {
            let samples = samples
            let marks = hourMarks
            Chart {
                ForEach(Self.segments(samples).filter(\.isDay)) { segment in
                    ForEach(segment.samples) { sample in
                        AreaMark(
                            x: .value("Time", sample.time),
                            yStart: .value("Horizon", 0.0),
                            yEnd: .value("Elevation", sample.elevation),
                            series: .value("Part", "area \(segment.id)")
                        )
                        .foregroundStyle(LinearGradient(
                            colors: [Color.yellow.opacity(0.28), Color.yellow.opacity(0.04)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.5)
                        ))
                        .alignsMarkStylesWithPlotArea()
                    }
                }
                ForEach(samples) { sample in
                    LineMark(x: .value("Time", sample.time), y: .value("Elevation", sample.elevation), series: .value("Part", "curve"))
                        .foregroundStyle(.primary.opacity(0.28))
                        .lineStyle(Self.curveStyle)
                }
                ForEach(Self.segments(samples).filter(\.isDay)) { segment in
                    ForEach(segment.samples) { sample in
                        LineMark(
                            x: .value("Time", sample.time),
                            y: .value("Elevation", sample.elevation),
                            series: .value("Part", "day \(segment.id)")
                        )
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineStyle(Self.curveStyle)
                    }
                }
                RuleMark(y: .value("Horizon", 0.0))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                ForEach([day.firstLight, day.lastLight].compactMap { $0 }, id: \.self) { time in
                    PointMark(x: .value("Time", time), y: .value("Elevation", Sun.elevation(at: time, coordinate: coordinate)))
                        .symbolSize(20)
                        .foregroundStyle(.primary.opacity(0.7))
                }
                if let now {
                    let elevation = Sun.elevation(at: now, coordinate: coordinate)
                    PointMark(x: .value("Time", now), y: .value("Elevation", elevation))
                        .symbol { sunMarker(elevation: elevation) }
                }
            }
            .chartXScale(domain: day.start...max(day.end, day.start.addingTimeInterval(1)))
            .chartYScale(domain: -scale...scale)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: marks.map(\.time)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                        .foregroundStyle(value.index == 0 ? Color.clear : Color.primary.opacity(0.1))
                    AxisValueLabel(anchor: .topLeading) {
                        Text(String(format: "%02d", marks[value.index].hour))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .frame(height: 198)
        }

        private static let curveStyle = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)

        /// Degrees at the top and bottom edge: the most the sun can reach at this
        /// latitude, so every day shares one scale.
        private var scale: Double {
            min(90, 90 - abs(coordinate.latitude) + 23.44) + 4
        }

        private var samples: [Sample] {
            let length = SunPathChart.length(of: day)
            let steps = Int(length / 600)
            return (0...steps).map { i in
                let time = day.start.addingTimeInterval(min(Double(i) * 600, length))
                return Sample(time: time, elevation: Sun.elevation(at: time, coordinate: coordinate))
            }
        }

        private static func segments(_ samples: [Sample]) -> [Segment] {
            var segments: [Segment] = []
            var current: [Sample] = []
            for sample in samples {
                if let last = current.last, (last.elevation > 0) != (sample.elevation > 0) {
                    let t = last.elevation / (last.elevation - sample.elevation)
                    let crossing = Sample(
                        time: last.time.addingTimeInterval(sample.time.timeIntervalSince(last.time) * t),
                        elevation: 0
                    )
                    segments.append(Segment(id: segments.count, isDay: last.elevation > 0, samples: current + [crossing]))
                    current = [crossing]
                }
                current.append(sample)
            }
            if let last = current.last {
                segments.append(Segment(id: segments.count, isDay: last.elevation > 0, samples: current))
            }
            return segments
        }

        private var hourMarks: [(hour: Int, time: Date)] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return [0, 6, 12, 18].compactMap { hour in
                calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start).map { (hour, $0) }
            }
        }

        @ViewBuilder
        private func sunMarker(elevation: Double) -> some View {
            if elevation > 0 {
                Circle()
                    .fill(.white)
                    .frame(width: 18, height: 18)
                    .shadow(color: .white.opacity(0.9), radius: 8)
                    .shadow(color: .yellow.opacity(0.5), radius: 14)
            } else {
                Circle()
                    .fill(Color(red: 0.22, green: 0.24, blue: 0.32))
                    .frame(width: 14, height: 14)
                    .overlay { Circle().stroke(Color.primary.opacity(0.75), lineWidth: 1.2) }
            }
        }
    }
}

#Preview {
    @Previewable @State var selectedTime: Date?
    let coordinate = CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384)
    let timeZone = TimeZone(identifier: "Europe/Helsinki")!
    SunPathChart(
        day: Sun.day(containing: .now, coordinate: coordinate, timeZone: timeZone),
        coordinate: coordinate,
        timeZone: timeZone,
        now: .now,
        selectedTime: $selectedTime
    )
    .padding()
}
