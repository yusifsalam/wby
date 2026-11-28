import CoreLocation
import SwiftUI

/// Sunrise, sunset and twilight per forecast day with the sun's path across
/// the day, plus this year's monthly averages.
struct SunDetailView: View {
    let details: [DayDetail]
    let coordinate: CLLocationCoordinate2D
    let timeZone: TimeZone
    let elevationMeters: Double

    private let year: Sun.Year
    @State private var selection: String
    @State private var selectedTime: Date?

    init(details: [DayDetail], coordinate: CLLocationCoordinate2D, timeZone: TimeZone, elevationMeters: Double) {
        self.details = details
        self.coordinate = coordinate
        self.timeZone = timeZone
        self.elevationMeters = elevationMeters
        self.year = Sun.year(containing: .now, coordinate: coordinate, timeZone: timeZone, elevationMeters: elevationMeters)
        self._selection = State(initialValue: DayDetail.initialSelection(in: details))
    }

    var body: some View {
        DaySheetContainer(
            details: details,
            isLoadingHours: false,
            selection: $selection,
            isAvailable: { $0.date != nil }
        ) { detail in
            if let date = detail.date {
                let day = Sun.day(containing: date, coordinate: coordinate, timeZone: timeZone, elevationMeters: elevationMeters)
                VStack(alignment: .leading, spacing: 12) {
                    headline(day, isToday: detail.isToday)
                    SunPathChart(
                        day: day,
                        coordinate: coordinate,
                        timeZone: timeZone,
                        now: detail.isToday ? .now : nil,
                        selectedTime: $selectedTime
                    )
                }
                rows(day)
                    .weatherCard()
            }
            averages
            DetailSection(title: "About First and Last Light") {
                Text("First light and last light mark the start and end of civil twilight, when the sun is less than 6° below the horizon. The sky is bright enough to be outside without artificial light.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Sunrise and Sunset")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selection) { selectedTime = nil }
    }

    // MARK: - Headline

    private struct HeadlineValues {
        let value: String
        var label: String?
        let caption: String
    }

    private func headline(_ day: Sun.Day, isToday: Bool) -> some View {
        let values = headlineValues(day, isToday: isToday)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(values.value)
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                if let label = values.label {
                    Text(label)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            Text(values.caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func headlineValues(_ day: Sun.Day, isToday: Bool) -> HeadlineValues {
        if let selectedTime {
            return momentValues(day, at: selectedTime)
        }
        guard let sunrise = day.sunrise, let sunset = day.sunset else {
            return day.polar == .midnightSun
                ? HeadlineValues(value: "Midnight Sun", caption: "The sun stays above the horizon all day.")
                : HeadlineValues(value: "Polar Night", caption: "The sun stays below the horizon all day.")
        }
        let total = "Total daylight: \(SunFormat.duration(day.daylight))"
        guard isToday else {
            return HeadlineValues(value: time(sunset), label: "Sunset", caption: total)
        }
        let now = Date()
        if now < sunrise {
            let caption = day.firstLight.map { "First light: \(time($0))" } ?? total
            return HeadlineValues(value: time(sunrise), label: "Sunrise", caption: caption)
        }
        if now < sunset {
            return HeadlineValues(
                value: time(sunset),
                label: "Sunset",
                caption: "Daylight remaining: \(SunFormat.duration(sunset.timeIntervalSince(now)))"
            )
        }
        return HeadlineValues(value: time(sunset), label: "Sunset", caption: total)
    }

    private func momentValues(_ day: Sun.Day, at moment: Date) -> HeadlineValues {
        let elevation = Sun.elevation(at: moment, coordinate: coordinate)
        let caption: String
        if let sunrise = day.sunrise, let sunset = day.sunset {
            if moment < sunrise {
                caption = "Sunrise in \(SunFormat.duration(sunrise.timeIntervalSince(moment)))"
            } else if moment < sunset {
                caption = "Sunset in \(SunFormat.duration(sunset.timeIntervalSince(moment)))"
            } else {
                caption = "\(SunFormat.duration(moment.timeIntervalSince(sunset))) after sunset"
            }
        } else {
            let degrees = Int(abs(elevation).rounded())
            caption = "Sun \(degrees)° \(elevation >= 0 ? "above" : "below") the horizon"
        }
        return HeadlineValues(value: time(moment), label: phase(day, at: moment, elevation: elevation), caption: caption)
    }

    private func phase(_ day: Sun.Day, at moment: Date, elevation: Double) -> String {
        let isDay = if let sunrise = day.sunrise, let sunset = day.sunset {
            moment >= sunrise && moment < sunset
        } else {
            day.polar == .midnightSun
        }
        if isDay { return "Daylight" }
        if elevation >= -6 { return "Civil Twilight" }
        if elevation >= -12 { return "Nautical Twilight" }
        if elevation >= -18 { return "Astronomical Twilight" }
        return "Night"
    }

    // MARK: - Rows

    private func rows(_ day: Sun.Day) -> some View {
        let items: [(String, String)] = [
            ("First Light", day.firstLight.map(time) ?? "None"),
            ("Sunrise", day.sunrise.map(time) ?? "None"),
            ("Sunset", day.sunset.map(time) ?? "None"),
            ("Last Light", day.lastLight.map(time) ?? "None"),
            ("Total Daylight", SunFormat.duration(day.daylight)),
        ]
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

    // MARK: - Monthly averages

    private var averages: some View {
        DetailSection(title: "Sunrise and Sunset Averages") {
            VStack(alignment: .leading, spacing: 2) {
                Text(longestLine)
                Text(shortestLine)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)

            VStack(spacing: 0) {
                ForEach(year.months) { month in
                    monthRow(month)
                }
            }
        }
    }

    private var longestLine: String {
        if let range = year.midnightSun {
            return "Midnight sun: \(dateRange(range))"
        }
        return "Longest daylight: \(SunFormat.duration(year.longest.daylight)), \(SunFormat.monthDay(year.longest.start, timeZone: timeZone))"
    }

    private var shortestLine: String {
        if let range = year.polarNight {
            return "Polar night: \(dateRange(range))"
        }
        return "Shortest daylight: \(SunFormat.duration(year.shortest.daylight)), \(SunFormat.monthDay(year.shortest.start, timeZone: timeZone))"
    }

    private func dateRange(_ range: ClosedRange<Date>) -> String {
        "\(SunFormat.monthDay(range.lowerBound, timeZone: timeZone))–\(SunFormat.monthDay(range.upperBound, timeZone: timeZone))"
    }

    private func monthRow(_ month: Sun.MonthAverage) -> some View {
        let name = Self.monthSymbols[month.month - 1]
        let rise = month.sunrise.map(SunFormat.clock(minutes:)) ?? "–"
        let set = month.sunset.map(SunFormat.clock(minutes:)) ?? "–"
        return HStack(spacing: 10) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .frame(width: 36, alignment: .leading)
            Text(rise)
                .frame(width: 40, alignment: .trailing)
            monthBar(month)
            Text(set)
                .frame(width: 44, alignment: .trailing)
        }
        .font(.subheadline)
        .monospacedDigit()
        .padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(monthAccessibility(month, name: Self.fullMonthSymbols[month.month - 1]))
    }

    private func monthBar(_ month: Sun.MonthAverage) -> some View {
        let dayMinutes = 24.0 * 60
        let span: (Double, Double)? = switch (month.sunrise, month.sunset, month.polar) {
        case let (rise?, set?, _): (rise / dayMinutes, min(set / dayMinutes, 1))
        case (_, _, .midnightSun): (0, 1)
        default: nil
        }
        return GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.primary.opacity(0.14))
                if let span {
                    Capsule()
                        .fill(Color.cyan)
                        .frame(width: max(width * (span.1 - span.0), 4))
                        .offset(x: width * span.0)
                }
            }
        }
        .frame(height: 5)
    }

    private func monthAccessibility(_ month: Sun.MonthAverage, name: String) -> String {
        if let rise = month.sunrise, let set = month.sunset {
            return "\(name): average sunrise \(SunFormat.clock(minutes: rise)), sunset \(SunFormat.clock(minutes: set))"
        }
        return "\(name): \(month.polar == .midnightSun ? "midnight sun" : "polar night")"
    }

    private func time(_ date: Date) -> String {
        SunFormat.time(date, timeZone: timeZone)
    }

    private static let monthSymbols: [String] = DateFormatter.posix.shortMonthSymbols
    private static let fullMonthSymbols: [String] = DateFormatter.posix.monthSymbols
}

private extension DateFormatter {
    static let posix: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

#Preview {
    NavigationStack {
        SunDetailView(
            details: DayDetail.build(days: PreviewData.makeDaily(), hours: [], timeZone: TimeZone(identifier: "Europe/Helsinki")!),
            coordinate: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!,
            elevationMeters: 32
        )
    }
}
