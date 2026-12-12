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
    @State private var selectedType: String?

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

    private var selectedEntry: LeaderboardEntry? {
        guard let selectedType else { return nil }
        return response?.leaderboard.first { $0.type == selectedType }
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
                    if let entry = selectedEntry {
                        detail(entry)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    } else {
                        grid(response.leaderboard)
                            .transition(.move(edge: .leading).combined(with: .opacity))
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
            if selectedEntry != nil {
                Button("Back", systemImage: "chevron.backward") {
                    withAnimation(.snappy) { selectedType = nil }
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .medium))
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(.primary)
                #if os(macOS)
                .keyboardShortcut(.cancelAction)
                #endif
            } else {
                GlassCloseButton { dismiss() }
            }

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

    private func grid(_ entries: [LeaderboardEntry]) -> some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(entries.filter { $0.type != "biggest_swing" }) { entry in
                    tile(entry)
                }
            }
            ForEach(entries.filter { $0.type == "biggest_swing" }) { entry in
                tile(entry)
            }
        }
    }

    private func tile(_ entry: LeaderboardEntry) -> some View {
        Button {
            withAnimation(.snappy) { selectedType = entry.type }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(cardTitle(for: entry.type), systemImage: cardIcon(for: entry.type))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.forward")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }

                valueText(entry, size: 34)

                Text(entry.placeName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(tileSubtitle(for: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .weatherCard()
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the stations ranked next")
    }

    private func detail(_ entry: LeaderboardEntry) -> some View {
        let ranking = [entry] + (entry.runnersUp ?? [])
        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                if entry.lat != nil, entry.lon != nil {
                    RankingMap(ranking: ranking)
                        .frame(height: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Label(cardTitle(for: entry.type), systemImage: cardIcon(for: entry.type))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(entry.placeName)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.primary)

                valueText(entry, size: 48)

                if let swing = swingText(for: entry) {
                    Text(swing)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                }

                Text(subtitle(for: entry))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .weatherCard()
            .fixedSize(horizontal: false, vertical: true)

            if ranking.count > 1 {
                VStack(spacing: 0) {
                    ForEach(ranking.indices, id: \.self) { index in
                        if index > 0 {
                            Divider()
                        }
                        rankRow(rank: index + 1, ranking[index])
                    }
                }
                .weatherCard()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func rankRow(rank: Int, _ entry: LeaderboardEntry) -> some View {
        HStack(spacing: 12) {
            RankBadge(rank: rank)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.stationName)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(subtitle(for: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(formattedValue(entry.value))
                    .font(.title3.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(entry.unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func valueText(_ entry: LeaderboardEntry, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(formattedValue(entry.value))
                .font(.system(size: size, weight: .light))
                .foregroundStyle(.primary)
            Text(entry.unit)
                .font(size >= 40 ? .title3 : .subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func cardTitle(for type: String) -> String {
        switch type {
        case "coldest": return "COLDEST"
        case "warmest": return "WARMEST"
        case "windiest": return "WINDIEST"
        case "wettest": return "WETTEST"
        case "biggest_swing": return "BIGGEST SWING"
        default: return type.uppercased()
        }
    }

    private func cardIcon(for type: String) -> String {
        switch type {
        case "coldest": return "snowflake"
        case "warmest": return "sun.max.fill"
        case "windiest": return "wind"
        case "wettest": return "cloud.rain.fill"
        case "biggest_swing": return "arrow.up.arrow.down"
        default: return "chart.bar"
        }
    }

    private func formattedValue(_ value: Double) -> String {
        value.displayText(decimals: 1)
    }

    private func swingText(for entry: LeaderboardEntry) -> String? {
        guard let low = entry.low, let high = entry.high,
              let lowAt = entry.lowAt, let highAt = entry.highAt
        else { return nil }
        let lowText = "\(low.displayText(decimals: 1))°"
        let highText = "\(high.displayText(decimals: 1))°"
        return lowAt <= highAt
            ? "Rose from \(lowText) to \(highText)"
            : "Fell from \(highText) to \(lowText)"
    }

    private func subtitle(for entry: LeaderboardEntry) -> String {
        guard showsDistance else { return relativeTime(entry.observedAt) }
        let distText = entry.distanceKm < 1
            ? "<1 km away"
            : "\(Int(entry.distanceKm.rounded())) km away"
        let agoText = relativeTime(entry.observedAt)
        return "\(distText) \u{00B7} \(agoText)"
    }

    private func tileSubtitle(for entry: LeaderboardEntry) -> String {
        guard let swing = swingText(for: entry) else { return relativeTime(entry.observedAt) }
        return "\(swing) \u{00B7} \(relativeTime(entry.observedAt))"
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
            if let selectedType, !result.leaderboard.contains(where: { $0.type == selectedType }) {
                self.selectedType = nil
            }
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

private struct RankBadge: View {
    let rank: Int
    var isHighlighted = false

    var body: some View {
        let diameter: CGFloat = rank == 1 ? 26 : 22
        Text("\(rank)")
            .font(.system(size: rank == 1 ? 12 : 11, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(rank == 1 ? Color.red : Color(white: 0.42), in: .circle)
            .overlay { Circle().stroke(.white, lineWidth: 2) }
            .scaleEffect(isHighlighted ? 1.25 : 1)
            .animation(.snappy(duration: 0.2), value: isHighlighted)
    }
}

private struct RankingMap: View {
    let ranking: [LeaderboardEntry]

    @State private var highlighted: Int?
    @State private var calloutSize: CGSize = .zero

    private struct Pin: Identifiable {
        let rank: Int
        let entry: LeaderboardEntry
        let coordinate: CLLocationCoordinate2D
        var id: Int { rank }
    }

    private var pins: [Pin] {
        ranking.enumerated().compactMap { index, entry in
            guard let lat = entry.lat, let lon = entry.lon else { return nil }
            return Pin(rank: index + 1, entry: entry, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }

    private var key: String {
        pins.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" }.joined(separator: ";")
    }

    var body: some View {
        let pins = pins
        MapReader { proxy in
            Map(initialPosition: .region(Self.region(fitting: pins.map(\.coordinate))), interactionModes: []) {
                ForEach(pins.reversed()) { pin in
                    Annotation(pin.entry.stationName, coordinate: pin.coordinate, anchor: .center) {
                        RankBadge(rank: pin.rank, isHighlighted: highlighted == pin.rank)
                            .contentShape(.circle)
                            .onTapGesture {
                                highlighted = highlighted == pin.rank ? nil : pin.rank
                            }
                            .onHover { hovering in
                                if hovering {
                                    highlighted = pin.rank
                                } else if highlighted == pin.rank {
                                    highlighted = nil
                                }
                            }
                            .accessibilityElement()
                            .accessibilityLabel("\(pin.rank). \(pin.entry.stationName), \(Self.valueText(pin.entry))")
                            .accessibilityAddTraits(.isButton)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .overlay {
                GeometryReader { geometry in
                    if let rank = highlighted,
                       let pin = pins.first(where: { $0.rank == rank }),
                       let point = proxy.convert(pin.coordinate, to: .local) {
                        callout(for: pin)
                            .fixedSize()
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { calloutSize = $0 }
                            .position(calloutCenter(pin: point, in: geometry.size))
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
            }
            .animation(.snappy(duration: 0.2), value: highlighted)
        }
        .id(key)
    }

    private func calloutCenter(pin point: CGPoint, in mapSize: CGSize) -> CGPoint {
        let margin: CGFloat = 8
        let gap: CGFloat = 18
        let halfWidth = calloutSize.width / 2
        let halfHeight = calloutSize.height / 2
        let x = min(max(point.x, halfWidth + margin), mapSize.width - halfWidth - margin)
        let above = point.y - gap - halfHeight
        let y = above - halfHeight >= margin ? above : point.y + gap + halfHeight
        return CGPoint(x: x, y: y)
    }

    private func callout(for pin: Pin) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(pin.rank). \(pin.entry.stationName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(Self.valueText(pin.entry))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private static func valueText(_ entry: LeaderboardEntry) -> String {
        "\(entry.value.displayText(decimals: 1)) \(entry.unit)"
    }

    private static func region(fitting points: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = points.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 64.9, longitude: 25.5),
                latitudinalMeters: 1_200_000,
                longitudinalMeters: 1_200_000
            )
        }
        let lats = points.map(\.latitude)
        let lons = points.map(\.longitude)
        let minLat = lats.min() ?? first.latitude, maxLat = lats.max() ?? first.latitude
        let minLon = lons.min() ?? first.longitude, maxLon = lons.max() ?? first.longitude
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let metersPerDegree = 111_000.0
        let latMeters = (maxLat - minLat) * metersPerDegree * 1.4 + 60_000
        let lonMeters = (maxLon - minLon) * metersPerDegree * cos(center.latitude * .pi / 180) * 1.4 + 60_000
        return MKCoordinateRegion(
            center: center,
            latitudinalMeters: max(250_000, latMeters),
            longitudinalMeters: max(250_000, lonMeters)
        )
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
                    LeaderboardEntry(type: "warmest", stationName: "Helsinki Kaisaniemi", municipality: "Helsinki", lat: 60.18, lon: 24.94, value: 8.1, unit: "°C", distanceKm: 12, observedAt: Date(timeIntervalSinceNow: -300)),
                    LeaderboardEntry(
                        type: "coldest", stationName: "Enontekiö Kilpisjärvi", municipality: "Enontekiö", lat: 69.05, lon: 20.79, value: -12.3, unit: "°C", distanceKm: 980, observedAt: Date(timeIntervalSinceNow: -600),
                        runnersUp: [
                            LeaderboardEntry(type: "coldest", stationName: "Utsjoki Kevo", municipality: "Utsjoki", lat: 69.76, lon: 27.01, value: -11.8, unit: "°C", distanceKm: 1060, observedAt: Date(timeIntervalSinceNow: -600)),
                            LeaderboardEntry(type: "coldest", stationName: "Inari Kirakkajärvi", municipality: "Inari", lat: 69.58, lon: 28.89, value: -11.2, unit: "°C", distanceKm: 1050, observedAt: Date(timeIntervalSinceNow: -1200)),
                            LeaderboardEntry(type: "coldest", stationName: "Kittilä Pokka", municipality: "Kittilä", lat: 68.17, lon: 25.78, value: -10.9, unit: "°C", distanceKm: 900, observedAt: Date(timeIntervalSinceNow: -600)),
                            LeaderboardEntry(type: "coldest", stationName: "Salla Naruska", municipality: "Salla", lat: 67.13, lon: 29.75, value: -10.1, unit: "°C", distanceKm: 820, observedAt: Date(timeIntervalSinceNow: -600)),
                            LeaderboardEntry(type: "coldest", stationName: "Savukoski Tulppio", municipality: "Savukoski", lat: 67.97, lon: 29.63, value: -9.7, unit: "°C", distanceKm: 900, observedAt: Date(timeIntervalSinceNow: -1800)),
                        ]
                    ),
                    LeaderboardEntry(type: "wettest", stationName: "Kotka Rankki", municipality: "Kotka", lat: 60.38, lon: 26.96, value: 11.5, unit: "mm", distanceKm: 105, observedAt: Date(timeIntervalSinceNow: -3600)),
                    LeaderboardEntry(type: "windiest", stationName: "Utö", municipality: "Utö", lat: 59.78, lon: 21.37, value: 18.4, unit: "m/s", distanceKm: 195, observedAt: Date(timeIntervalSinceNow: -120)),
                    LeaderboardEntry(type: "biggest_swing", stationName: "Utsjoki Kevo", municipality: "Utsjoki", lat: 69.76, lon: 27.01, value: 30.8, unit: "°C", distanceKm: 1060, observedAt: Date(timeIntervalSinceNow: -600), low: -27.2, high: 3.6, lowAt: Date(timeIntervalSinceNow: -600), highAt: Date(timeIntervalSinceNow: -4 * 86400)),
                ]
            ),
            disableAutoLoad: true
        )
    }
}
