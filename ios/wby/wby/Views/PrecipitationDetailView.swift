import SwiftUI

/// The expanded precipitation card: a day strip, the day's total with an
/// hourly intensity histogram, the hourly chance of precipitation, and a
/// short summary.
struct PrecipitationDetailView: View {
    let details: [DayDetail]
    let isLoadingHours: Bool

    @State private var selection: String
    @State private var selectedHour: HourlyForecast?
    @State private var selectedChanceHour: HourlyForecast?

    init(details: [DayDetail], isLoadingHours: Bool) {
        self.details = details
        self.isLoadingHours = isLoadingHours
        self._selection = State(initialValue: DayDetail.initialSelection(in: details))
    }

    var body: some View {
        DaySheetContainer(details: details, isLoadingHours: isLoadingHours, selection: $selection) { detail in
            content(detail)
        }
        .navigationTitle("Precipitation")
        .inlineNavigationTitle()
        .onChange(of: selection) {
            selectedHour = nil
            selectedChanceHour = nil
        }
    }

    @ViewBuilder
    private func content(_ detail: DayDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headline(detail)
            PrecipitationAmountChart(detail: detail, selectedHour: $selectedHour)
            legend(detail)
        }

        DetailSection(title: "Chance of Precipitation") {
            Text(chanceCaption(detail))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            DayLineChart(
                detail: detail,
                series: [
                    DayChartSeries(
                        value: \.pop,
                        stroke: AnyShapeStyle(Color.cyan),
                        lineWidth: 3,
                        fill: AnyShapeStyle(LinearGradient(
                            colors: [Color.cyan.opacity(0.45), Color.cyan.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )),
                        tracksSelection: true
                    ),
                ],
                scale: ChartScale(min: 0, max: 100, ticks: ChartScale.ticks(from: 0, to: 100, step: 20)),
                axisLabel: { "\(Int($0))%" },
                selectedHour: $selectedChanceHour
            ) { _ in
                EmptyView()
            }
            .padding(.top, 4)
            Text("The day's chance is the highest chance of any hour.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        if let summary = summary(detail) {
            DetailSection(title: "Daily Summary") {
                Text(summary)
                    .font(.subheadline)
            }
        }

        DetailSection(title: "About Precipitation") {
            Text("Amounts are FMI's forecast of liquid water per hour. Snow totals are shown as fresh snow depth, estimated at 1–1.5 cm per mm of water. Light precipitation is under 2.5 mm an hour, moderate up to 7.6 mm, and heavy above that.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Headline

    private func headline(_ detail: DayDetail) -> some View {
        let amount: String
        var unit: String? = "mm"
        let caption: String
        var time: String?
        if let hour = selectedHour {
            let mm = hour.precipitation1h ?? 0
            let kind = PrecipitationKind.of(hour)
            if mm > 0, kind == .snow {
                amount = PrecipitationIntensity.label(for: mm)
                unit = nil
                caption = kind.label
            } else {
                amount = PrecipitationIntensity.amountText(mm)
                caption = mm > 0
                    ? "\(PrecipitationIntensity.label(for: mm)) \(kind.label.lowercased())"
                    : "None"
            }
            time = detail.timeLabel(hour.time)
        } else if isSnowOnly(detail) {
            amount = PrecipitationIntensity.snowDepthText(detail.precipitation ?? 0)
            unit = "cm"
            caption = "Total snowfall for the day"
        } else {
            amount = PrecipitationIntensity.amountText(detail.precipitation ?? 0)
            caption = "Total for the day"
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(amount)
                    .font(.system(size: 34, weight: .semibold))
                if let unit {
                    Text(unit)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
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

    @ViewBuilder
    private func legend(_ detail: DayDetail) -> some View {
        let kinds = Set(detail.hours.filter { ($0.precipitation1h ?? 0) > 0 }.map(PrecipitationKind.of))
        if kinds.count > 1 || kinds.contains(.sleet) || kinds.contains(.snow) {
            HStack(spacing: 16) {
                ForEach(PrecipitationKind.allCases.filter(kinds.contains), id: \.self) { kind in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(kind.color)
                            .frame(width: 8, height: 12)
                        Text(kind.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !isSnowOnly(detail) {
                    Text("mm/h")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func isSnowOnly(_ detail: DayDetail) -> Bool {
        let wet = detail.hours.filter { ($0.precipitation1h ?? 0) >= 0.05 }
        return (detail.precipitation ?? 0) >= 0.05 && !wet.isEmpty && wet.allSatisfy { PrecipitationKind.of($0) == .snow }
    }

    // MARK: - Chance

    private func chanceCaption(_ detail: DayDetail) -> String {
        if let hour = selectedChanceHour {
            return "\(detail.timeLabel(hour.time)): \(DayDetail.formatPercent(hour.pop ?? 0))"
        }
        return "\(detail.shortTitle)'s chance: \(DayDetail.formatPercent(detail.popMax ?? 0))"
    }

    // MARK: - Summary

    private func summary(_ detail: DayDetail) -> String? {
        guard detail.hours.contains(where: { $0.precipitation1h != nil }) else { return nil }
        let total = detail.precipitation ?? 0
        let wet = detail.hours.filter { ($0.precipitation1h ?? 0) >= 0.05 }
        guard total >= 0.05, let first = wet.first, let last = wet.last,
              let peak = wet.max(by: { ($0.precipitation1h ?? 0) < ($1.precipitation1h ?? 0) }),
              let peakAmount = peak.precipitation1h else {
            return "\(detail.summaryLead), no precipitation is expected."
        }
        let kinds = PrecipitationKind.allCases.filter { kind in wet.contains { PrecipitationKind.of($0) == kind } }
        let kindText = kinds.map { $0.label.lowercased() }.formatted(.list(type: .and, width: .standard))
        let amount = kinds == [.snow]
            ? "\(PrecipitationIntensity.snowDepthText(total, prose: true)) cm"
            : "\(PrecipitationIntensity.amountText(total)) mm"
        var text = "\(detail.summaryLead), \(amount) of \(kindText) is expected"
        if first.time == last.time {
            text += " around \(detail.timeLabel(first.time))."
        } else {
            text += " between \(detail.timeLabel(first.time)) and \(detail.timeLabel(last.time.addingTimeInterval(3600)))"
            text += kinds == [.snow]
                ? ", heaviest around \(detail.timeLabel(peak.time))."
                : ", heaviest around \(detail.timeLabel(peak.time)) at \(PrecipitationIntensity.amountText(peakAmount)) mm an hour."
        }
        return text
    }
}

#Preview {
    NavigationStack {
        PrecipitationDetailView(
            details: DayDetail.build(
                days: PreviewData.makeDaily(),
                hours: PreviewData.makeFullDay(),
                timeZone: TimeZone(identifier: "Europe/Helsinki")!
            ),
            isLoadingHours: false
        )
    }
}
