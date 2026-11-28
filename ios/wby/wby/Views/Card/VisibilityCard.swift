import SwiftUI

struct VisibilityCard: View {
    let current: CurrentConditions
    var onOpen: (() -> Void)?

    var body: some View {
        if let onOpen {
            Button(action: onOpen) {
                card.overlay(alignment: .topTrailing) {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(16)
                }
            }
            .buttonStyle(.plain)
        } else {
            card
        }
    }

    private var card: some View {
        HalfCard(
            title: "VISIBILITY",
            icon: "eye",
            keyValue: current.resolvedVisibility.map(VisibilityFormat.value) ?? "--",
            keyValueUnit: current.resolvedVisibility.map(VisibilityFormat.unit),
            description: current.resolvedVisibility.map { VisibilityLevel(meters: $0).sentence }
        )
    }
}

#Preview {
    ZStack {
        Color.blue.opacity(0.4).ignoresSafeArea()
        VisibilityCard(
            current: CurrentConditions(
                temperature: -6,
                feelsLike: -11,
                windSpeed: 3.2,
                windGust: 5.6,
                windDirection: 250,
                humidity: 84,
                pressure: 1012,
                visibility: 37000,
                observedAt: .now
            ),
            onOpen: {}
        )
        .padding()
    }
}
