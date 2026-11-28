import SwiftUI

/// The expanded humidity card: a day strip, the current or selected humidity
/// and dew point over an hourly chart, a short summary, and the day's average
/// compared with a neighboring day.
struct HumidityDetailView: View {
    let details: [DayDetail]
    let current: CurrentConditions
    let isLoadingHours: Bool

    @State private var selection: String
    @State private var selectedHour: HourlyForecast?

    init(details: [DayDetail], current: CurrentConditions, isLoadingHours: Bool) {
        self.details = details
        self.current = current
        self.isLoadingHours = isLoadingHours
        self._selection = State(initialValue: DayDetail.initialSelection(in: details))
    }

    var body: some View {
        DaySheetContainer(
            details: details,
            isLoadingHours: isLoadingHours,
            selection: $selection,
            isAvailable: { detail in detail.hours.contains { $0.humidity != nil } }
        ) { detail in
            content(detail)
        }
        .navigationTitle("Humidity")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selection) { selectedHour = nil }
    }

    @ViewBuilder
    private func content(_ detail: DayDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headline(detail)
            HumidityChart(detail: detail, selectedHour: $selectedHour)
        }

        if let summary = summary(detail) {
            DetailSection(title: "Daily Summary") {
                Text(summary)
                    .font(.subheadline)
            }
        }

        if let comparison = comparison(for: detail) {
            DetailSection(title: "Daily Comparison") {
                Text(comparison.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                VStack(spacing: 8) {
                    comparisonBar(comparison.selected, highlighted: true)
                    comparisonBar(comparison.other, highlighted: false)
                }
                .padding(.top, 4)
            }
        }

        DetailSection(title: "About Relative Humidity") {
            Text("Relative humidity is how much water vapor the air holds compared with the most it could hold at its temperature. Warmer air can hold more, so the same moisture reads as lower humidity in the afternoon than at night. The dew point is the temperature the air would need to cool to for dew or frost to form; the closer it is to the air temperature, the more humid it feels.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Headline

    private func headline(_ detail: DayDetail) -> some View {
        let humidity: Double?
        let caption: String
        var time: String?
        if let hour = selectedHour {
            humidity = hour.humidity
            caption = dewPointCaption(hour.dewPoint)
            time = detail.timeLabel(hour.time)
        } else if detail.isToday, let value = current.resolvedHumidity ?? currentHour(detail)?.humidity {
            humidity = value
            caption = dewPointCaption(current.resolvedDewPoint ?? currentHour(detail)?.dewPoint)
        } else {
            humidity = detail.humidityAvg
            caption = humidity == nil ? "No data" : "Daily average"
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(humidity.map { "\(Int($0.rounded()))" } ?? "--")
                    .font(.system(size: 34, weight: .semibold))
                    .contentTransition(.numericText())
                Text("%")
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

    private func dewPointCaption(_ dewPoint: Double?) -> String {
        dewPoint.map { "Dew point: \($0.displayText())°" } ?? "Dew point: --"
    }

    private func currentHour(_ detail: DayDetail) -> HourlyForecast? {
        let now = Date()
        return detail.hours.last { $0.time <= now }
    }

    // MARK: - Summary

    private func summary(_ detail: DayDetail) -> String? {
        guard let average = detail.humidityAvg else { return nil }
        var text = "\(detail.summaryLead), the average humidity is \(DayDetail.formatPercent(average))."
        let dewPoints = detail.hours.compactMap(\.dewPoint)
        if let low = dewPoints.min(), let high = dewPoints.max() {
            let lowText = low.displayText()
            let highText = high.displayText()
            text += lowText == highText
                ? " The dew point is around \(highText)°."
                : " The dew point is \(lowText)° to \(highText)°."
        }
        return text
    }

    // MARK: - Comparison

    private struct ComparisonDay {
        let label: String
        let value: Double
    }

    private struct Comparison {
        let text: String
        let selected: ComparisonDay
        let other: ComparisonDay
    }

    /// Compares with the day before, or with tomorrow when the selected day is
    /// the first one the forecast has.
    private func comparison(for detail: DayDetail) -> Comparison? {
        guard let index = details.firstIndex(where: { $0.id == detail.id }) else { return nil }
        let otherIndex = index > 0 ? index - 1 : index + 1
        guard details.indices.contains(otherIndex),
              let value = detail.humidityAvg,
              let otherValue = details[otherIndex].humidityAvg else { return nil }
        let other = details[otherIndex]
        let relation: String
        if abs(value.rounded() - otherValue.rounded()) < 3 {
            relation = "similar to"
        } else {
            relation = value > otherValue ? "higher than" : "lower than"
        }
        return Comparison(
            text: "The average humidity \(detail.phraseName) is \(relation) \(other.phraseName).",
            selected: ComparisonDay(label: detail.shortTitle, value: value),
            other: ComparisonDay(label: other.shortTitle, value: otherValue)
        )
    }

    private func comparisonBar(_ day: ComparisonDay, highlighted: Bool) -> some View {
        ComparisonBar(
            label: day.label,
            value: day.value,
            valueText: DayDetail.formatPercent(day.value),
            peak: 100,
            highlighted: highlighted
        )
    }
}

#Preview {
    let timeZone = TimeZone(identifier: "Europe/Helsinki")!
    NavigationStack {
        HumidityDetailView(
            details: DayDetail.build(days: PreviewData.makeDaily(), hours: PreviewData.makeFullDay(), timeZone: timeZone),
            current: CurrentConditions(
                temperature: -2,
                feelsLike: -6,
                windSpeed: 3,
                windGust: 6,
                windDirection: 200,
                humidity: 85,
                dewPoint: -5,
                pressure: 1010,
                observedAt: .now
            ),
            isLoadingHours: false
        )
    }
}
