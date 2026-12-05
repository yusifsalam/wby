import SwiftUI
import WidgetKit

struct WidgetMessageView: View {
    let entry: WeatherEntry
    let problem: WidgetProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetLocationLabel(entry: entry)
            Spacer(minLength: 0)
            Image(systemName: symbolName)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(problem.message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var symbolName: String {
        switch problem {
        case .locationUnavailable: "location.slash"
        case .locationRemoved: "mappin.slash"
        case .weatherUnavailable: "icloud.slash"
        }
    }
}

#Preview(as: .systemSmall) {
    WeatherWidget()
} timeline: {
    WeatherEntry(
        date: .now,
        locationID: WeatherPageLink.currentLocationID,
        place: nil,
        weather: nil,
        problem: .locationUnavailable
    )
}
