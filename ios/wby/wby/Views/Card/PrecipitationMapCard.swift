import CoreLocation
import SwiftUI

struct PrecipitationMapCard: View {
    let coordinate: CLLocationCoordinate2D
    let weatherService: WeatherService
    let timeZone: TimeZone
    let refreshToken: Date?
    let disableAutoLoad: Bool
    let onOpenMap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var snapshot: PrecipitationMapSnapshot?
    @State private var failed = false

    private var loadKey: String {
        let place = String(format: "%.2f,%.2f", coordinate.latitude, coordinate.longitude)
        let scheme = colorScheme == .dark ? "dark" : "light"
        let refresh = Int(refreshToken?.timeIntervalSinceReferenceDate ?? 0)
        return "\(place),\(scheme),\(refresh)"
    }

    var body: some View {
        Button(action: onOpenMap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("PRECIPITATION MAP", systemImage: "cloud.rain")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                #if os(iOS)
                mapImage
                    .frame(maxWidth: .infinity)
                    .aspectRatio(
                        PrecipitationMapSnapshotLoader.size.width / PrecipitationMapSnapshotLoader.size.height,
                        contentMode: .fit
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                #else
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
                    .overlay { mapImage }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                #endif
                HStack {
                    if let statusText {
                        Text(statusText)
                    }
                    Spacer()
                    if let dataTime = snapshot?.dataTime {
                        Text("Radar \(dataTime, format: timeFormat)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .weatherCard()
        }
        .buttonStyle(.plain)
        .task(id: loadKey) {
            guard !disableAutoLoad else { return }
            let result = await PrecipitationMapSnapshotLoader.shared.snapshot(
                for: coordinate,
                colorScheme: colorScheme,
                weatherService: weatherService
            )
            guard !Task.isCancelled else { return }
            snapshot = result
            failed = result == nil
        }
    }

    @ViewBuilder
    private var mapImage: some View {
        if let snapshot {
            snapshot.image.image
                .resizable()
                .scaledToFill()
        } else {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    if failed {
                        Label("Map unavailable", systemImage: "map")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                            .tint(.secondary)
                    }
                }
        }
    }

    private var statusText: String? {
        guard let snapshot else { return failed ? Self.openMapHint : "Loading radar…" }
        return snapshot.dataTime == nil ? "Radar unavailable" : nil
    }

    private static var openMapHint: String {
        #if os(iOS)
        "Tap to open the map"
        #else
        "Click to open the map"
        #endif
    }

    private var timeFormat: Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone)
    }
}

#Preview {
    ZStack {
        Color.blue.opacity(0.45).ignoresSafeArea()
        PrecipitationMapCard(
            coordinate: CLLocationCoordinate2D(latitude: 60.1699, longitude: 24.9384),
            weatherService: WeatherService(),
            timeZone: TimeZone(identifier: "Europe/Helsinki")!,
            refreshToken: nil,
            disableAutoLoad: true,
            onOpenMap: {}
        )
        .padding()
    }
}
