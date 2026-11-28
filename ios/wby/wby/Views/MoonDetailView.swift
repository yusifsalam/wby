import CoreLocation
import SwiftUI

/// The moon at a chosen hour: phase, rise and set, distance, and a month
/// calendar of phases. The scrubber spans the previous month through twelve
/// months ahead.
struct MoonDetailView: View {
    let coordinate: CLLocationCoordinate2D
    let timeZone: TimeZone

    private let start: Date
    private let hourCount: Int
    private let nowHour: Int
    @State private var hour: Int

    init(coordinate: CLLocationCoordinate2D, timeZone: TimeZone, now: Date = .now) {
        self.coordinate = coordinate
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let start = calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth
        let end = calendar.date(byAdding: .month, value: 13, to: thisMonth) ?? thisMonth
        self.start = start
        self.hourCount = Int(end.timeIntervalSince(start) / 3600)
        self.nowHour = Int(now.timeIntervalSince(start) / 3600)
        self._hour = State(initialValue: nowHour)
    }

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

                MoonTimeScrubber(start: start, hourCount: hourCount, timeZone: timeZone, hour: $hour)
                    .accessibilityValue(dateLine(date))

                rows(moon: moon, date: date)
                    .weatherCard()

                DetailSection(title: "Calendar") {
                    MoonCalendarView(
                        range: start...start.addingTimeInterval(Double(hourCount - 1) * 3600),
                        selectedDate: date,
                        timeZone: timeZone,
                        onSelect: select
                    )
                }
            }
            .padding()
        }
        .navigationTitle("Moon")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if hour != nowHour {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Now") {
                        withAnimation(.snappy) { hour = nowHour }
                    }
                }
            }
        }
    }

    private func rows(moon: Moon.Snapshot, date: Date) -> some View {
        let events = Moon.events(onDayOf: date, latitude: coordinate.latitude, longitude: coordinate.longitude, timeZone: timeZone)
        let rise = events.first { $0.kind == .rise }
        let set = events.first { $0.kind == .set }
        var timed: [(String, Date?)] = [("Moonrise", rise?.time), ("Moonset", set?.time)]
        timed.sort { ($0.1 ?? .distantFuture) < ($1.1 ?? .distantFuture) }
        var items: [(String, String)] = [("Illumination", MoonFormat.illumination(moon.illumination))]
        for (label, time) in timed {
            items.append((label, time.map { MoonFormat.time($0, timeZone: timeZone) } ?? "None"))
        }
        items.append(("Next Full Moon", MoonFormat.daysUntil(Moon.nextFullMoon(after: date), from: date)))
        items.append(("Distance", MoonFormat.distance(moon.distanceKm)))
        return VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Divider().overlay(Color.primary.opacity(0.16))
                }
                HStack {
                    Text(item.0)
                    Spacer()
                    Text(item.1)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.subheadline)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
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
