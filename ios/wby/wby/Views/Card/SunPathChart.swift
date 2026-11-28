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

    @State private var scrubbing: Bool?

    private struct Sample {
        let time: Date
        let elevation: Double
    }

    var body: some View {
        let samples = samples
        VStack(spacing: 4) {
            plot(samples)
                .frame(height: 180)
            axis
        }
        .accessibilityHidden(true)
    }

    private var length: TimeInterval {
        max(day.end.timeIntervalSince(day.start), 1)
    }

    /// Degrees at the top and bottom edge: the most the sun can reach at this
    /// latitude, so every day shares one scale.
    private var scale: Double {
        min(90, 90 - abs(coordinate.latitude) + 23.44) + 4
    }

    private var samples: [Sample] {
        let steps = Int(length / 600)
        return (0...steps).map { i in
            let time = day.start.addingTimeInterval(min(Double(i) * 600, length))
            return Sample(time: time, elevation: Sun.elevation(at: time, coordinate: coordinate))
        }
    }

    private var hourMarks: [(hour: Int, time: Date)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return [0, 6, 12, 18].compactMap { hour in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start).map { (hour, $0) }
        }
    }

    private func x(_ time: Date, width: CGFloat) -> CGFloat {
        CGFloat(min(max(time.timeIntervalSince(day.start) / length, 0), 1)) * width
    }

    private func y(_ elevation: Double, height: CGFloat) -> CGFloat {
        height / 2 - CGFloat(elevation / scale) * height / 2
    }

    private func plot(_ samples: [Sample]) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let horizonY = height / 2
            let points = samples.map { CGPoint(x: x($0.time, width: width), y: y($0.elevation, height: height)) }
            let curve = Path { path in path.addLines(points) }
            let aboveHorizon = Rectangle()
                .frame(height: horizonY)
                .frame(maxHeight: .infinity, alignment: .top)

            ZStack(alignment: .topLeading) {
                Path { path in
                    for mark in hourMarks where mark.hour > 0 {
                        let markX = x(mark.time, width: width)
                        path.move(to: CGPoint(x: markX, y: 0))
                        path.addLine(to: CGPoint(x: markX, y: height))
                    }
                }
                .stroke(.primary.opacity(0.1), lineWidth: 1)

                Path { path in
                    path.move(to: CGPoint(x: 0, y: horizonY))
                    path.addLines(points)
                    path.addLine(to: CGPoint(x: width, y: horizonY))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [Color.yellow.opacity(0.28), Color.yellow.opacity(0.04)],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.5)
                    )
                )
                .mask(aboveHorizon)

                curve
                    .stroke(.primary.opacity(0.28), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                curve
                    .stroke(.primary.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .mask(aboveHorizon)

                Path { path in
                    path.move(to: CGPoint(x: 0, y: horizonY))
                    path.addLine(to: CGPoint(x: width, y: horizonY))
                }
                .stroke(.primary.opacity(0.6), lineWidth: 1.5)

                ForEach([day.firstLight, day.lastLight].compactMap { $0 }, id: \.self) { time in
                    Circle()
                        .fill(.primary.opacity(0.7))
                        .frame(width: 5, height: 5)
                        .position(
                            x: x(time, width: width),
                            y: y(Sun.elevation(at: time, coordinate: coordinate), height: height)
                        )
                }

                if let now {
                    sunMarker(elevation: Sun.elevation(at: now, coordinate: coordinate))
                        .position(
                            x: x(now, width: width),
                            y: y(Sun.elevation(at: now, coordinate: coordinate), height: height)
                        )
                }

                if let selectedTime {
                    let selectedX = x(selectedTime, width: width)
                    Rectangle()
                        .fill(.primary.opacity(0.85))
                        .frame(width: 1.5, height: height)
                        .position(x: selectedX, y: height / 2)
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .overlay { Circle().stroke(Color.black.opacity(0.7), lineWidth: 1.5) }
                        .position(
                            x: selectedX,
                            y: y(Sun.elevation(at: selectedTime, coordinate: coordinate), height: height)
                        )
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
                let offset = (fraction * length / 60).rounded() * 60
                let time = day.start.addingTimeInterval(min(offset, length - 60))
                if time != selectedTime {
                    selectedTime = time
                }
            }
            .onEnded { _ in
                scrubbing = nil
                selectedTime = nil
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

    private var axis: some View {
        GeometryReader { geo in
            ForEach(hourMarks, id: \.hour) { mark in
                Text(String(format: "%02d", mark.hour))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .position(x: x(mark.time, width: geo.size.width) + 9, y: 7)
            }
        }
        .frame(height: 14)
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
