import CoreLocation
import MapKit
import SwiftUI

enum LeaderboardTimeframe: String, CaseIterable {
    case now = "now"
    case oneHour = "1h"
    case oneDay = "24h"
    case threeDays = "3d"
    case sevenDays = "7d"

    var label: String {
        switch self {
        case .now: "Now"
        case .oneHour: "1h"
        case .oneDay: "24h"
        case .threeDays: "3d"
        case .sevenDays: "7d"
        }
    }
}

struct LeaderboardView: View {
    let locationService: LocationService
    let weatherService: WeatherService
    private let initialResponse: LeaderboardResponse?
    private let disableAutoLoad: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var response: LeaderboardResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var timeframe: LeaderboardTimeframe = .now
    @State private var showsDistance = false

    private static let fallbackCoordinate = CLLocationCoordinate2D(latitude: 64.9, longitude: 25.5)

    init(
        locationService: LocationService,
        weatherService: WeatherService,
        initialResponse: LeaderboardResponse? = nil,
        disableAutoLoad: Bool = false
    ) {
        self.locationService = locationService
        self.weatherService = weatherService
        self.initialResponse = initialResponse
        self.disableAutoLoad = disableAutoLoad
        _response = State(initialValue: initialResponse)
    }

    private var scene: WeatherScene {
        let isNight = Sun.isNight(
            coordinate: locationService.coordinate ?? Self.fallbackCoordinate,
            date: .now,
            timeZone: TimeZone(identifier: "Europe/Helsinki")!,
            elevationMeters: 0
        )
        return isNight ? .clearNight : .clearDay
    }

    var body: some View {
        let scene = scene
        let foreground: Color = scene.prefersLightForeground ? .white : .primary
        ZStack {
            LinearGradient(
                colors: scene.gradientColors,
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            #if os(iOS)
            list(foreground: foreground)
                .safeAreaBar(edge: .top) {
                    topBar
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
            #else
            VStack(spacing: 0) {
                topBar
                    .padding([.horizontal, .top])
                list(foreground: foreground)
            }
            #endif
        }
        .task(id: timeframe) {
            guard !disableAutoLoad else { return }
            await fetchLeaderboard()
        }
    }

    private func list(foreground: Color) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                if let response, !response.leaderboard.isEmpty {
                    ForEach(response.leaderboard) { entry in
                        leaderboardCard(entry)
                    }
                } else if isLoading {
                    ProgressView("Loading leaderboard...")
                        .tint(foreground)
                        .foregroundStyle(foreground)
                        .padding(.top, 100)
                } else {
                    ContentUnavailableView(
                        "No Leaderboard Data",
                        systemImage: "chart.bar",
                        description: Text(errorMessage ?? PlatformText.refreshHint)
                    )
                    .foregroundStyle(foreground)
                }
            }
            .padding()
        }
        .scrollBounceBehavior(.always)
        .refreshable {
            guard !disableAutoLoad else { return }
            await fetchLeaderboard()
        }
    }

    private var topBar: some View {
        HStack {
            GlassCloseButton { dismiss() }

            Spacer()

            #if os(macOS)
            timeframePicker
                .fixedSize()

            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await fetchLeaderboard() }
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .medium))
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(.primary)
            .keyboardShortcut("r")
            .disabled(disableAutoLoad)
            #else
            timeframePicker
                .frame(width: 200)
            #endif
        }
    }

    private var timeframePicker: some View {
        Picker("Timeframe", selection: $timeframe) {
            ForEach(LeaderboardTimeframe.allCases, id: \.self) { tf in
                Text(tf.label).tag(tf)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func leaderboardCard(_ entry: LeaderboardEntry) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Label(cardTitle(for: entry.type), systemImage: cardIcon(for: entry.type))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(entry.stationName)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.primary)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(formattedValue(entry.value))
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.primary)
                    Text(entry.unit)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                Text(subtitle(for: entry))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let lat = entry.lat, let lon = entry.lon {
                Spacer(minLength: 12)
                stationMap(lat: lat, lon: lon)
            }
        }
        .frame(minHeight: 180)
        .fixedSize(horizontal: false, vertical: true)
        .weatherCard()
    }

    private func stationMap(lat: Double, lon: Double) -> some View {
        StationMapSnapshot(lat: lat, lon: lon)
            .frame(width: 150)
            .frame(maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func cardTitle(for type: String) -> String {
        switch type {
        case "coldest": return "COLDEST IN FINLAND"
        case "warmest": return "WARMEST IN FINLAND"
        case "windiest": return "WINDIEST IN FINLAND"
        default: return type.uppercased()
        }
    }

    private func cardIcon(for type: String) -> String {
        switch type {
        case "coldest": return "snowflake"
        case "warmest": return "sun.max.fill"
        case "windiest": return "wind"
        default: return "chart.bar"
        }
    }

    private func formattedValue(_ value: Double) -> String {
        value.displayText(decimals: 1)
    }

    private func subtitle(for entry: LeaderboardEntry) -> String {
        guard showsDistance else { return relativeTime(entry.observedAt) }
        let distText = entry.distanceKm < 1
            ? "<1 km away"
            : "\(Int(entry.distanceKm.rounded())) km away"
        let agoText = relativeTime(entry.observedAt)
        return "\(distText) \u{00B7} \(agoText)"
    }

    private func relativeTime(_ date: Date) -> String {
        let seconds = Int(-date.timeIntervalSinceNow)
        if seconds < 60 { return "just now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return "\(days)d ago"
    }

    private func fetchLeaderboard() async {
        let userCoordinate = locationService.coordinate
        let coord = userCoordinate ?? Self.fallbackCoordinate
        isLoading = response == nil
        do {
            let result = try await weatherService.fetchLeaderboard(lat: coord.latitude, lon: coord.longitude, timeframe: timeframe.rawValue)
            guard !Task.isCancelled else { return }
            response = result
            showsDistance = userCoordinate != nil
            errorMessage = nil
            isLoading = false
        } catch {
            if (error as? WeatherError)?.isCancellation == true { return }
            isLoading = false
            if response == nil {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

private struct StationMapSnapshot: View {
    let lat: Double
    let lon: Double

    @State private var image: RenderedImage?

    var body: some View {
        Group {
            if let image {
                image.image
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
            }
        }
        .task(id: "\(lat),\(lon)") {
            image = await Self.snapshotCache.snapshot(lat: lat, lon: lon)
        }
    }

    @MainActor
    private static let snapshotCache = MapSnapshotCache()
}

@MainActor
private final class MapSnapshotCache {
    private var cache: [String: RenderedImage] = [:]

    func snapshot(lat: Double, lon: Double) async -> RenderedImage? {
        let key = "\(lat),\(lon)"
        if let cached = cache[key] { return cached }

        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            latitudinalMeters: 800_000,
            longitudinalMeters: 800_000
        )
        options.size = CGSize(width: 300, height: 360)
        options.pointOfInterestFilter = .excludingAll

        guard let snapshot = try? await MKMapSnapshotter(options: options).start(),
              let image = MapSnapshotCompositor.compose(snapshot, draw: { canvas in
                  let pin = canvas.point(for: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                  canvas.drawDot(at: pin, diameter: 16, fill: MapSnapshotCompositor.systemRed)
              })
        else { return nil }
        cache[key] = image
        return image
    }
}

#Preview {
    ZStack {
        LinearGradient(
            colors: [.blue.opacity(0.6), .blue.opacity(0.3)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()

        LeaderboardView(
            locationService: LocationService(),
            weatherService: WeatherService(),
            initialResponse: LeaderboardResponse(
                timeframe: "now",
                leaderboard: [
                    LeaderboardEntry(type: "coldest", stationName: "Enontekiö Kilpisjärvi", lat: 69.05, lon: 20.79, value: -12.3, unit: "°C", distanceKm: 980, observedAt: Date(timeIntervalSinceNow: -600)),
                    LeaderboardEntry(type: "warmest", stationName: "Helsinki Kaisaniemi", lat: 60.18, lon: 24.94, value: 8.1, unit: "°C", distanceKm: 12, observedAt: Date(timeIntervalSinceNow: -300)),
                    LeaderboardEntry(type: "windiest", stationName: "Utö", lat: 59.78, lon: 21.37, value: 18.4, unit: "m/s", distanceKm: 195, observedAt: Date(timeIntervalSinceNow: -120)),
                ]
            ),
            disableAutoLoad: true
        )
    }
}
