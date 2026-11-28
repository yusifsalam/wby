import Charts
import SwiftUI

/// Turns a sideways drag on a full-day chart into the nearest of `hours`.
struct ChartHourSelection: ViewModifier {
    let detail: DayDetail
    let hours: [HourlyForecast]
    @Binding var selectedHour: HourlyForecast?

    @State private var selectedX: Double?

    private func x(_ hour: HourlyForecast) -> Double {
        Double(detail.localHour(of: hour.time)) + 0.5
    }

    func body(content: Content) -> some View {
        content
            .chartXSelection(value: $selectedX)
            .onChange(of: selectedX) {
                guard let selectedX else {
                    selectedHour = nil
                    return
                }
                let nearest = hours.min { abs(x($0) - selectedX) < abs(x($1) - selectedX) }
                if nearest?.time != selectedHour?.time {
                    selectedHour = nearest
                }
            }
    }
}

extension View {
    func chartHourSelection(
        in detail: DayDetail,
        hours: [HourlyForecast],
        selection: Binding<HourlyForecast?>
    ) -> some View {
        modifier(ChartHourSelection(detail: detail, hours: hours, selectedHour: selection))
    }
}
