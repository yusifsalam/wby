import SwiftUI

/// The expanded visibility card: a day strip, the current or selected
/// visibility with an hourly chart (measured before now, Harmonie's forecast
/// after), and a short summary.
struct VisibilityDetailView: View {
    let details: [DayDetail]
    let current: CurrentConditions
    let observed: ObservedVisibility?
    let isLoadingHours: Bool

    @State private var selection: String
    @State private var selectedHour: HourlyForecast?

    private let observedByHour: [Date: Double]

    init(details: [DayDetail], current: CurrentConditions, observed: ObservedVisibility?, isLoadingHours: Bool) {
        self.details = details
        self.current = current
        self.observed = observed
        self.isLoadingHours = isLoadingHours
        self.observedByHour = Dictionary(
            (observed?.hourly ?? []).map { ($0.time, $0.visibility) },
            uniquingKeysWith: { first, _ in first }
        )
        self._selection = State(initialValue: DayDetail.initialSelection(in: details))
    }

    var body: some View {
        DaySheetContainer(
            details: details,
            isLoadingHours: isLoadingHours,
            selection: $selection,
            isAvailable: { detail in detail.hours.contains { visibility(at: $0) != nil } },
            unavailableMessage: "The visibility forecast reaches about two and a half days ahead."
        ) { detail in
            content(detail)
        }
        .navigationTitle("Visibility")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selection) { selectedHour = nil }
    }

    /// Measured visibility for hours already past, the forecast otherwise.
    private func visibility(at hour: HourlyForecast) -> Double? {
        if hour.time.addingTimeInterval(3600) <= Date(), let measured = observedByHour[hour.time] {
            return measured
        }
        return hour.visibility
    }

    @ViewBuilder
    private func content(_ detail: DayDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headline(detail)
            chart(detail)
        }

        if let summary = summary(detail) {
            DetailSection(title: "Daily Summary") {
                Text(summary)
                    .font(.subheadline)
            }
        }

        DetailSection(title: "About Visibility") {
            Text(aboutText(detail))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Headline

    private func headline(_ detail: DayDetail) -> some View {
        let value: String
        let unit: String
        let caption: String
        var time: String?
        if let hour = selectedHour {
            let meters = visibility(at: hour)
            value = meters.map(VisibilityFormat.value) ?? "--"
            unit = meters.map(VisibilityFormat.unit) ?? "km"
            caption = meters.map { VisibilityLevel(meters: $0).label } ?? "No data"
            time = detail.timeLabel(hour.time)
        } else if detail.isToday, let meters = current.resolvedVisibility ?? currentHourValue(detail) {
            value = VisibilityFormat.value(meters)
            unit = VisibilityFormat.unit(meters)
            caption = VisibilityLevel(meters: meters).label
        } else if let (low, high) = extremes(detail) {
            if VisibilityFormat.text(low) == VisibilityFormat.text(high) {
                value = VisibilityFormat.value(high)
                unit = VisibilityFormat.unit(high)
            } else {
                (value, unit) = VisibilityFormat.range(low, high)
            }
            caption = "Range for the day"
        } else {
            value = "--"
            unit = "km"
            caption = "No data"
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 34, weight: .semibold))
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let time {
                    Text(time)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func currentHourValue(_ detail: DayDetail) -> Double? {
        let now = Date()
        return detail.hours.last { $0.time <= now }.flatMap(visibility(at:))
    }

    private func extremes(_ detail: DayDetail) -> (low: Double, high: Double)? {
        let values = detail.hours.compactMap(visibility(at:))
        guard let low = values.min(), let high = values.max() else { return nil }
        return (low, high)
    }

    // MARK: - Chart

    private func chart(_ detail: DayDetail) -> some View {
        VisibilityChart(detail: detail, visibility: visibility(at:), selectedHour: $selectedHour)
    }

    // MARK: - Summary

    private func summary(_ detail: DayDetail) -> String? {
        let hours = detail.hours.filter { visibility(at: $0) != nil }
        let values = hours.compactMap(visibility(at:)).sorted()
        guard let low = values.first, let high = values.last else { return nil }
        let typical = VisibilityLevel(meters: values[values.count / 2])
        let range = VisibilityFormat.text(low) == VisibilityFormat.text(high)
            ? "around \(VisibilityFormat.text(high))"
            : "at \(rangeText(low, high))"
        var text = "\(detail.summaryLead), the visibility will be \(typical.label.lowercased()), \(range)."
        let lowest = VisibilityLevel(meters: low)
        if lowest.isLimited, lowest != typical,
           let hour = hours.min(by: { (visibility(at: $0) ?? 0) < (visibility(at: $1) ?? 0) }) {
            text += " It drops to \(VisibilityFormat.text(low)) around \(detail.timeLabel(hour.time))."
        }
        return text
    }

    private func rangeText(_ low: Double, _ high: Double) -> String {
        if (low < 1000) == (high < 1000) {
            let range = VisibilityFormat.range(low, high)
            return range.value.replacingOccurrences(of: "–", with: " to ") + " \(range.unit)"
        }
        return "\(VisibilityFormat.text(low)) to \(VisibilityFormat.text(high))"
    }

    // MARK: - About

    private func aboutText(_ detail: DayDetail) -> String {
        var text = "Visibility is how far away objects can be clearly seen. Fog, mist, precipitation, and haze reduce it."
        if detail.isToday, let observed {
            text += " Past hours are measured at \(observed.station.name)."
        }
        text += " The forecast comes from FMI's Harmonie model, which reaches about two and a half days ahead and reports 75 km when nothing limits the view."
        return text
    }
}

#Preview {
    let timeZone = TimeZone(identifier: "Europe/Helsinki")!
    let hours = PreviewData.makeFullDay()
    NavigationStack {
        VisibilityDetailView(
            details: DayDetail.build(days: PreviewData.makeDaily(), hours: hours, timeZone: timeZone),
            current: CurrentConditions(
                temperature: -2,
                feelsLike: -6,
                windSpeed: 3,
                windGust: 6,
                windDirection: 200,
                humidity: 90,
                pressure: 1010,
                visibility: 28000,
                observedAt: .now
            ),
            observed: ObservedVisibility(
                station: StationInfo(name: "Helsinki Kaisaniemi", distanceKm: 0.6),
                hourly: hours.prefix(12).enumerated().map { i, hour in
                    .init(time: hour.time, visibility: [24_000, 18_000, 15_000, 16_000][i % 4])
                }
            ),
            isLoadingHours: false
        )
    }
}
