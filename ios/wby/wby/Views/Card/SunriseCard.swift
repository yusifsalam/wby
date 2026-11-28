import CoreLocation
import SwiftUI

struct SunriseCard: View {
    let coordinate: CLLocationCoordinate2D
    let referenceDate: Date
    let elevationMeters: Double?
    let timeZone: TimeZone
    var days: [DailyForecast] = []

    @State private var showingDetail = false

    private func progress(for times: Sun.Day) -> CGFloat {
        guard let sunrise = times.sunrise, let sunset = times.sunset else { return 0.5 }
        let total = sunset.timeIntervalSince(sunrise)
        guard total > 0 else { return 0.5 }
        let value = referenceDate.timeIntervalSince(sunrise) / total
        return CGFloat(min(max(value, 0), 1))
    }

    var body: some View {
        if days.isEmpty {
            card
        } else {
            Button {
                showingDetail = true
            } label: {
                card.overlay(alignment: .topTrailing) {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(16)
                }
            }
            .buttonStyle(.plain)
            .coversWeatherBackground(showingDetail)
            .sheet(isPresented: $showingDetail) {
                NavigationStack {
                    SunDetailView(
                        details: DayDetail.build(days: days, hours: [], timeZone: timeZone),
                        coordinate: coordinate,
                        timeZone: timeZone,
                        elevationMeters: elevationMeters ?? 0
                    )
                    .detailSheetChrome()
                }
            }
        }
    }

    private var card: some View {
        let times = Sun.day(
            containing: referenceDate,
            coordinate: coordinate,
            timeZone: timeZone,
            elevationMeters: elevationMeters ?? 0
        )
        return HalfCard(
            title: "SUNRISE",
            icon: "sunrise",
            keyValue: timeText(times.sunrise),
            description: "Sunset: \(timeText(times.sunset))"
        ) {
            sunCurve(progress: progress(for: times))
        }
    }

    private func sunCurve(progress: CGFloat) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let midY = height * 0.58
            let amp = height * 0.33
            let dayStartX = width * 0.25
            let dayEndX = width * 0.75
            let markerX = dayStartX + (dayEndX - dayStartX) * progress
            let markerY = curveY(x: markerX, width: width, midY: midY, amplitude: amp)

            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: midY))
                    p.addLine(to: CGPoint(x: width, y: midY))
                }
                .stroke(Color.primary.opacity(0.35), lineWidth: 2)

                Path { p in
                    p.move(to: CGPoint(x: 0, y: curveY(x: 0, width: width, midY: midY, amplitude: amp)))
                    let step = max(width / 80, 1)
                    var x: CGFloat = step
                    while x <= width {
                        p.addLine(to: CGPoint(x: x, y: curveY(x: x, width: width, midY: midY, amplitude: amp)))
                        x += step
                    }
                }
                .stroke(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 4, lineCap: .round))

                Path { p in
                    p.move(to: CGPoint(x: dayStartX, y: curveY(x: dayStartX, width: width, midY: midY, amplitude: amp)))
                    let step = max((dayEndX - dayStartX) / 40, 1)
                    var x = dayStartX + step
                    while x <= dayEndX {
                        p.addLine(to: CGPoint(x: x, y: curveY(x: x, width: width, midY: midY, amplitude: amp)))
                        x += step
                    }
                }
                .stroke(Color.primary.opacity(0.24), style: StrokeStyle(lineWidth: 4, lineCap: .round))

                Circle()
                    .fill(Color(red: 0.22, green: 0.24, blue: 0.32))
                    .frame(width: 12, height: 12)
                    .overlay { Circle().stroke(Color.primary.opacity(0.75), lineWidth: 1.2) }
                    .position(x: markerX, y: markerY)
            }
        }
        .frame(height: 40)
    }

    private func curveY(x: CGFloat, width: CGFloat, midY: CGFloat, amplitude: CGFloat) -> CGFloat {
        guard width > 0 else { return midY }
        let angle = (x / width) * .pi * 2
        return midY + amplitude * cos(angle)
    }

    private func timeText(_ date: Date?) -> String {
        date.map { SunFormat.time($0, timeZone: timeZone) } ?? "--.--"
    }
}

#Preview {
    ZStack {
        Color.blue.opacity(0.4).ignoresSafeArea()
        SunriseCard(
            coordinate: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
            referenceDate: .now,
            elevationMeters: 32,
            timeZone: TimeZone(identifier: "Europe/Helsinki")!,
            days: PreviewData.makeDaily()
        )
        .padding()
    }
}
