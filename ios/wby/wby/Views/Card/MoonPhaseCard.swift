import CoreLocation
import SwiftUI

struct MoonPhaseCard: View {
    let coordinate: CLLocationCoordinate2D
    let referenceDate: Date
    let timeZone: TimeZone

    @State private var showingDetail = false

    var body: some View {
        Button {
            showingDetail = true
        } label: {
            card.overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(16)
            }
        }
        .buttonStyle(.plain)
        .coversWeatherBackground(showingDetail)
        .sheet(isPresented: $showingDetail) {
            NavigationStack {
                MoonDetailView(coordinate: coordinate, timeZone: timeZone)
                    .detailSheetChrome()
            }
        }
    }

    private var card: some View {
        let moon = Moon.snapshot(at: referenceDate)
        let moonset = Moon.nextMoonset(after: referenceDate, latitude: coordinate.latitude, longitude: coordinate.longitude)
        let fullMoon = Moon.nextFullMoon(after: referenceDate)
        return FullCard(
            title: moon.phaseName.uppercased(),
            icon: moon.symbolName,
            rows: [
                ("Illumination", MoonFormat.illumination(moon.illumination)),
                ("Next Moonset", moonset.map { MoonFormat.time($0, timeZone: timeZone) } ?? "--:--"),
                ("Next Full Moon", MoonFormat.daysUntil(fullMoon, from: referenceDate)),
            ]
        ) {
            MoonDiscView(
                phase: moon.phase,
                orientation: Moon.orientation(at: referenceDate)
            )
            .frame(width: 120, height: 120)
        }
    }
}

#Preview {
    ZStack {
        Color(red: 0.11, green: 0.33, blue: 0.73).ignoresSafeArea()
        MoonPhaseCard(
            coordinate: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
            referenceDate: .now,
            timeZone: TimeZone(identifier: "Europe/Helsinki")!
        )
        .padding()
    }
}
