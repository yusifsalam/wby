import SwiftUI

/// A month of moon phases, one disc per day at local noon. Tapping a day
/// selects it; the arrows page between months within `range`.
struct MoonCalendarView: View, Equatable {
    let range: ClosedRange<Date>
    let selectedDay: Date
    let timeZone: TimeZone
    let onSelect: (Date) -> Void

    @State private var month: Date

    init(range: ClosedRange<Date>, selectedDay: Date, timeZone: TimeZone, onSelect: @escaping (Date) -> Void) {
        self.range = range
        self.selectedDay = selectedDay
        self.timeZone = timeZone
        self.onSelect = onSelect
        self._month = State(initialValue: Self.monthStart(selectedDay, calendar: Self.calendar(timeZone)))
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.range == rhs.range && lhs.selectedDay == rhs.selectedDay && lhs.timeZone == rhs.timeZone
    }

    private var calendar: Calendar { Self.calendar(timeZone) }

    var body: some View {
        let calendar = calendar
        VStack(spacing: 12) {
            header(calendar: calendar)
            Grid(horizontalSpacing: 0, verticalSpacing: 6) {
                GridRow {
                    ForEach(Array(weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(weeks(calendar: calendar).enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            if let day {
                                dayCell(day, calendar: calendar)
                            } else {
                                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: Self.monthStart(selectedDay, calendar: calendar)) { _, newMonth in
            withAnimation(.snappy) { month = newMonth }
        }
    }

    private func header(calendar: Calendar) -> some View {
        HStack {
            stepButton("chevron.left", label: "Previous month", delta: -1, calendar: calendar)
            Spacer()
            Text(Self.monthTitle(month, timeZone: timeZone))
                .font(.headline)
            Spacer()
            stepButton("chevron.right", label: "Next month", delta: 1, calendar: calendar)
        }
    }

    private func stepButton(_ systemImage: String, label: String, delta: Int, calendar: Calendar) -> some View {
        let target = calendar.date(byAdding: .month, value: delta, to: month) ?? month
        let targetEnd = calendar.date(byAdding: .month, value: 1, to: target) ?? target
        let enabled = targetEnd > range.lowerBound && target < range.upperBound
        return Button {
            withAnimation(.snappy) { month = target }
        } label: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(.fill.tertiary, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func dayCell(_ day: Date, calendar: Calendar) -> some View {
        let noon = calendar.date(byAdding: .hour, value: 12, to: day) ?? day
        let moon = Moon.snapshot(at: noon)
        let selected = calendar.isDate(day, inSameDayAs: selectedDay)
        let today = calendar.isDateInToday(day)
        let enabled = range.contains(day)
        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 4) {
                MoonDiscView(phase: moon.phase)
                    .frame(width: 28, height: 28)
                Text("\(calendar.component(.day, from: day))")
                    .font(.caption.weight(today || selected ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(today ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.fill.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel("\(Self.accessibilityDate(day, timeZone: timeZone)), \(moon.phaseName), \(MoonFormat.illumination(moon.illumination))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The month's days in rows of seven, padded with blanks so each day
    /// lands under its weekday.
    private func weeks(calendar: Calendar) -> [[Date?]] {
        guard let days = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let leading = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        cells += days.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    private func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 2
        calendar.timeZone = timeZone
        return calendar
    }

    private static func monthStart(_ date: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private static func monthTitle(_ date: Date, timeZone: TimeZone) -> String {
        monthFormatter.timeZone = timeZone
        return monthFormatter.string(from: date)
    }

    private static func accessibilityDate(_ date: Date, timeZone: TimeZone) -> String {
        dayFormatter.timeZone = timeZone
        return dayFormatter.string(from: date)
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMMM d"
        return f
    }()
}

#Preview {
    @Previewable @State var selected = Date.now
    let timeZone = TimeZone(identifier: "Europe/Helsinki")!
    MoonCalendarView(
        range: Date.now.addingTimeInterval(-40 * 86400)...Date.now.addingTimeInterval(365 * 86400),
        selectedDay: selected,
        timeZone: timeZone,
        onSelect: { selected = $0 }
    )
    .padding()
}
