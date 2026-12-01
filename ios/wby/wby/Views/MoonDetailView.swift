import CoreLocation
import SwiftUI

/// The moon at a chosen hour: phase, rise and set, distance, and a month
/// calendar of phases. The scrubber spans the previous month through twelve
/// months ahead.
struct MoonDetailView: View {
    let coordinate: CLLocationCoordinate2D
    let timeZone: TimeZone

    private struct Window {
        let start: Date
        let hourCount: Int
        let nowHour: Int
    }

    @State private var window: Window
    @State private var hour: Int

    init(coordinate: CLLocationCoordinate2D, timeZone: TimeZone, now: Date = .now) {
        self.coordinate = coordinate
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let start = calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth
        let end = calendar.date(byAdding: .month, value: 13, to: thisMonth) ?? thisMonth
        let window = Window(
            start: start,
            hourCount: Int(end.timeIntervalSince(start) / 3600),
            nowHour: Int(now.timeIntervalSince(start) / 3600)
        )
        self._window = State(initialValue: window)
        self._hour = State(initialValue: window.nowHour)
    }

    private var start: Date { window.start }
    private var hourCount: Int { window.hourCount }
    private var nowHour: Int { window.nowHour }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private var selectedDate: Date {
        start.addingTimeInterval(Double(hour) * 3600)
    }

    var body: some View {
        let date = selectedDate
        let moon = Moon.snapshot(at: date)
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    MoonDiscView(
                        phase: moon.phase,
                        orientation: Moon.orientation(at: date)
                    )
                    .frame(width: 200, height: 200)
                    .padding(.vertical, 8)
                    Text(moon.phaseName)
                        .font(.title2.weight(.semibold))
                    Text(dateLine(date))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                #if os(macOS)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    if hour != nowHour {
                        Button("Now") {
                            withAnimation(.snappy) { hour = nowHour }
                        }
                    }
                }
                #endif

                MoonTimeScrubber(start: start, hourCount: hourCount, timeZone: timeZone, hour: $hour)
                    .accessibilityValue(dateLine(date))

                rows(moon: moon, date: date)
                    .weatherCard()

                DetailSection(title: "Calendar") {
                    MoonCalendarView(
                        range: start...start.addingTimeInterval(Double(hourCount - 1) * 3600),
                        selectedDay: calendar.startOfDay(for: date),
                        timeZone: timeZone,
                        onSelect: select
                    )
                    .equatable()
                }
            }
            .padding()
        }
        .navigationTitle("Moon")
        .inlineNavigationTitle()
        .toolbar {
            if hour != nowHour {
                ToolbarItem(placement: .trailingBar) {
                    Button("Now") {
                        withAnimation(.snappy) { hour = nowHour }
                    }
                }
            }
        }
    }

    private func rows(moon: Moon.Snapshot, date: Date) -> some View {
        VStack(spacing: 0) {
            InfoRow(label: "Illumination", value: MoonFormat.illumination(moon.illumination))
            InfoRowDivider()
            MoonRiseSetRows(
                day: calendar.startOfDay(for: date),
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                timeZone: timeZone
            )
            InfoRowDivider()
            InfoRow(label: "Next Full Moon", value: MoonFormat.daysUntil(Moon.nextFullMoon(after: date), from: date))
            InfoRowDivider()
            InfoRow(label: "Distance", value: MoonFormat.distance(moon.distanceKm))
        }
    }

    private func select(_ day: Date) {
        let hourOfDay = calendar.component(.hour, from: selectedDate)
        let target = calendar.date(byAdding: .hour, value: hourOfDay, to: day) ?? day
        let index = Int((target.timeIntervalSince(start) / 3600).rounded())
        withAnimation(.snappy) { hour = min(max(index, 0), hourCount - 1) }
    }

    /// "Saturday, November 28 at 11.00", with the year when it isn't this year.
    private func dateLine(_ date: Date) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: .now)
        let formatter = sameYear ? Self.dayFormatter : Self.dayYearFormatter
        formatter.timeZone = timeZone
        return "\(formatter.string(from: date)) at \(MoonFormat.time(date, timeZone: timeZone))"
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, MMMM d"
        return f
    }()

    private static let dayYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, MMMM d, yyyy"
        return f
    }()
}

#Preview {
    NavigationStack {
        MoonDetailView(
            coordinate: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
    }
}
