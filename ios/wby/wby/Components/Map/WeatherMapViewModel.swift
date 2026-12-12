import CoreLocation
import MapKit

struct OverlayMeta: Equatable {
    let dataTime: Date?
    let minTemp: Double?
    let maxTemp: Double?
}

enum TemperatureText {
    static func rounded(_ value: Double?) -> Int? {
        value.map { Int($0.rounded()) }
    }

    static func value(_ value: Int?) -> String {
        value.map { "\($0.displayText)°" } ?? "--°"
    }

    static func range(low: Int?, high: Int?) -> String {
        "L \(value(low))  H \(value(high))"
    }
}

struct FavoritePinWeather: Equatable {
    let current: Int?
    let low: Int?
    let high: Int?

    static func from(response: WeatherResponse) -> FavoritePinWeather {
        let today = response.dailyForecast.first
        return FavoritePinWeather(
            current: TemperatureText.rounded(response.current.resolvedTemperature ?? response.hourlyForecast.first?.temperature),
            low: TemperatureText.rounded(today?.low),
            high: TemperatureText.rounded(today?.high)
        )
    }
}

enum PreviewLoadState {
    case loading
    case loaded
    case failed
}

struct PreviewWeather: Equatable {
    let current: Int?
    let conditionText: String?
    let symbolCode: String?
    let low: Int?
    let high: Int?

    static func from(response: WeatherResponse) -> PreviewWeather {
        let today = response.dailyForecast.first
        return PreviewWeather(
            current: TemperatureText.rounded(response.current.resolvedTemperature ?? response.hourlyForecast.first?.temperature),
            conditionText: WeatherSymbols.conditionDescription(from: response),
            symbolCode: WeatherSymbols.primarySymbol(from: response),
            low: TemperatureText.rounded(today?.low),
            high: TemperatureText.rounded(today?.high)
        )
    }
}

struct OverlaySeed {
    let image: CGImage
    let bbox: MapBBox
}

/// One precipitation, aurora or air quality timeline frame as a
/// ready-to-apply overlay image, rendered client-side from a radar, nowcast,
/// GRIB, OVATION or SILAM grid. Air quality frames carry the stations'
/// measured index at that hour.
private struct PrecipFrame {
    let image: CGImage
    let dataTime: Date?
    let bbox: MapBBox
    var clipsToFinland = false
    var stations: [AirQualityMapStation] = []
}

@MainActor
@Observable
final class WeatherMapViewModel {
    enum WarningsStatus {
        case loading
        case loaded
        case unavailable
    }

    var meta: OverlayMeta?
    var selectedLayer: MapLayerKind
    var selectedTime: Date = Date()
    var isPlaying: Bool = false
    /// The warnings in force at the selected time, while the warnings layer
    /// is shown.
    private(set) var warningsAtSelectedTime: [MapWarning] = []
    /// Whether the warnings layer has FMI's warnings to draw from.
    private(set) var warningsStatus: WarningsStatus = .loading
    /// The warnings under the spot last tapped on the warnings layer, while
    /// their detail is open.
    var tappedWarnings: TappedWarnings?

    struct TappedWarnings: Identifiable {
        let id = UUID()
        let warnings: [MapWarning]
        /// The tapped spot as a fraction of the map's size, from the top left.
        let anchor: CGPoint
    }

    var scrubberPastSteps: Int { selectedLayer.scrubberPastSteps }
    var scrubberFutureSteps: Int { selectedLayer.scrubberFutureSteps }
    var scrubberStepSeconds: TimeInterval { selectedLayer.scrubberStepSeconds }
    private let playbackInterval: TimeInterval = 0.6

    private let favoritePinsMaxLatitudeDelta: CLLocationDegrees = 5.8
    private let overlayRefreshInterval: TimeInterval = 3 * 60
    private let overlaySize: Int = 512
    private let weatherStore: WeatherStore
    private let weatherService: WeatherService
    private let networkEnabled: Bool
    private let initialSamples: TemperatureSamplesResponse?
    private let metalRenderer: TemperatureMetalRenderer?
    // Internal plumbing — never read by views, so kept out of observation
    // tracking. This also keeps the nonisolated deinit able to touch the task
    // handles (tracked properties become main-actor-isolated accessors).
    @ObservationIgnored private weak var mapView: MKMapView?
    @ObservationIgnored private var samplesTask: Task<Void, Never>?
    @ObservationIgnored private var samplesLastFetchedAt: Date?
    @ObservationIgnored private var cachedSamples: TemperatureSamplesResponse?
    @ObservationIgnored private var samplesByHour: [Date: TemperatureSamplesResponse] = [:]
    @ObservationIgnored private var inflightSampleHours: Set<Date> = []
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var playbackTask: Task<Void, Never>?
    @ObservationIgnored private var cachedMetalOverlaySeed: OverlaySeed?
    @ObservationIgnored private var precipImagesByHour: [Date: PrecipFrame] = [:]
    // The 24h precip grid is fetched over a slightly padded bbox so the rendered
    // Finland extent stays strictly inside the grid (no transparent edge strip).
    private let precipGridBBox = MapBBox(minLon: 18.8, minLat: 58.8, maxLon: 32.2, maxLat: 71.7)
    @ObservationIgnored private var inflightPrecipHours: Set<Date> = []
    @ObservationIgnored private var warningsMap: WarningsMapResponse?
    @ObservationIgnored private var warningsFetchedAt: Date?
    @ObservationIgnored private var warningsTask: Task<Void, Never>?
    @ObservationIgnored private var precipPrefetchTask: Task<Void, Never>?
    @ObservationIgnored private var favoritePinSeeds: [UUID: FavoritePinWeather] = [:]
    @ObservationIgnored private var favoriteWeatherTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var previewAnnotation: PreviewPinAnnotation?
    @ObservationIgnored private var previewWeatherTask: Task<Void, Never>?
    @ObservationIgnored private var previewGeocodeTask: Task<Void, Never>?
    @ObservationIgnored private var favoriteLocations: [FavoriteLocation] = []
    @ObservationIgnored private var preferredCenter: CLLocationCoordinate2D?
    @ObservationIgnored private var didCenterOnPreferredLocation = false

    init(
        weatherStore: WeatherStore,
        networkEnabled: Bool = true,
        initialMeta: OverlayMeta? = nil,
        initialFavoriteWeather: [UUID: FavoritePinWeather] = [:],
        initialOverlaySeed: OverlaySeed? = nil,
        initialSamples: TemperatureSamplesResponse? = nil,
        selectedLayer: MapLayerKind = MapLayerKind.load()
    ) {
        self.weatherStore = weatherStore
        self.weatherService = weatherStore.service
        self.networkEnabled = networkEnabled
        self.cachedMetalOverlaySeed = initialOverlaySeed
        self.initialSamples = initialSamples
        self.metalRenderer = TemperatureMetalRenderer()
        self.meta = initialMeta
        self.selectedLayer = selectedLayer
        self.selectedTime = Self.snap(Date(), toSeconds: selectedLayer.scrubberStepSeconds)
        self.favoritePinSeeds = initialFavoriteWeather
        if let initialSamples {
            self.cachedSamples = initialSamples
        }
    }

    deinit {
        samplesTask?.cancel()
        prefetchTask?.cancel()
        precipPrefetchTask?.cancel()
        playbackTask?.cancel()
        favoriteWeatherTasks.values.forEach { $0.cancel() }
        previewWeatherTask?.cancel()
        previewGeocodeTask?.cancel()
    }

    /// Stops playback and loading and drops the cached frames, for when the
    /// map goes away before the model can be released.
    func shutDown() {
        stopPlayback()
        samplesTask?.cancel()
        prefetchTask?.cancel()
        precipPrefetchTask?.cancel()
        warningsTask?.cancel()
        warningsMap = nil
        warningsFetchedAt = nil
        warningsStatus = .loading
        favoriteWeatherTasks.values.forEach { $0.cancel() }
        favoriteWeatherTasks = [:]
        cancelPreviewTasks()
        samplesByHour = [:]
        precipImagesByHour = [:]
        cachedSamples = nil
        cachedMetalOverlaySeed = nil
    }

    func bind(mapView: MKMapView) {
        guard self.mapView !== mapView else { return }
        self.mapView = mapView
        didCenterOnPreferredLocation = false
        applyInitialRegion(on: mapView)
        updateFavoriteAnnotations(on: mapView, favorites: favoriteLocations)
        applyVisibilityForCurrentState()
        kickOffRefreshForCurrentState()
    }

    func setSelectedLayer(_ layer: MapLayerKind) {
        guard layer != selectedLayer else { return }
        // Tear down timeline state — both layers reuse the scrubber but with
        // different ranges and frame caches.
        stopPlayback()
        prefetchTask?.cancel()
        prefetchTask = nil
        precipPrefetchTask?.cancel()
        precipPrefetchTask = nil
        inflightSampleHours.removeAll()
        inflightPrecipHours.removeAll()
        // The two precipitation layers use different step granularities (5min vs
        // hourly), so their cached frames aren't interchangeable.
        precipImagesByHour.removeAll()
        selectedLayer = layer
        layer.save()
        // Snap selectedTime back into the new layer's range.
        selectedTime = snapToStep(Date())
        meta = nil
        applyVisibilityForCurrentState()
        kickOffRefreshForCurrentState()
        applySelectedTime()
    }

    func setFavoriteLocations(_ favorites: [FavoriteLocation]) {
        favoriteLocations = favorites
        guard let mapView else { return }
        updateFavoriteAnnotations(on: mapView, favorites: favorites)
    }

    func setPreferredCenter(_ coordinate: CLLocationCoordinate2D?) {
        preferredCenter = coordinate
        guard let mapView else { return }
        guard let coordinate, !didCenterOnPreferredLocation else { return }
        mapView.setRegion(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 1.2, longitudeDelta: 1.2)
            ),
            animated: true
        )
        didCenterOnPreferredLocation = true
    }

    func handleRegionDidChange(on mapView: MKMapView) {
        applyFavoritePinVisibility(on: mapView)
        refreshVisibleFavoriteWeather(on: mapView)
        // Refresh only the throttled "latest" overlay on region changes.
        // Don't touch precipitation here: its overlay covers all of Finland
        // and prefetchTimeline would cancel the in-flight fetches every pan.
        switch selectedLayer {
        case .temperature:
            scheduleSamplesRefresh()
        case .precipitation, .precipitation24h, .aurora, .airQuality:
            break
        case .warnings:
            refreshWarnings()
        }
    }

    func dropPreviewPin(at coordinate: CLLocationCoordinate2D, on mapView: MKMapView) {
        cancelPreviewTasks()
        removePreviewAnnotation(from: mapView)

        let annotation = PreviewPinAnnotation(coordinate: coordinate)
        annotation.placeName = formatFallbackPlaceName(coordinate)
        previewAnnotation = annotation
        mapView.addAnnotation(annotation)

        guard networkEnabled else {
            annotation.loadState = .failed
            refreshPreviewView(for: annotation, on: mapView)
            return
        }
        startPreviewWeatherFetch(for: annotation, on: mapView)
        startPreviewGeocode(for: annotation, on: mapView)
    }

    func dismissPreview(on mapView: MKMapView) {
        cancelPreviewTasks()
        removePreviewAnnotation(from: mapView)
    }

    /// Opens the warnings drawn at `coordinate` on the warnings layer.
    func showWarnings(at coordinate: CLLocationCoordinate2D, anchor: CGPoint) {
        guard selectedLayer == .warnings else { return }
        let warnings = WarningsMapOverlay.warnings(warningsAtSelectedTime, at: coordinate)
        guard !warnings.isEmpty else { return }
        tappedWarnings = TappedWarnings(warnings: warnings, anchor: anchor)
    }

    func updateFavoriteAnnotations(on mapView: MKMapView, favorites: [FavoriteLocation]) {
        let validIDs = Set(favorites.map(\.id))
        let staleTaskIDs = favoriteWeatherTasks.keys.filter { !validIDs.contains($0) }
        for id in staleTaskIDs {
            favoriteWeatherTasks[id]?.cancel()
            favoriteWeatherTasks[id] = nil
        }

        let existing = mapView.favoritePinAnnotations
        if !existing.isEmpty {
            mapView.removeAnnotations(existing)
        }
        let newAnnotations = favorites.map {
            FavoritePinAnnotation(
                id: $0.id,
                title: $0.name,
                coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude),
                weather: weatherStore.entry(for: $0.coordinate).map { FavoritePinWeather.from(response: $0.weather) }
                    ?? favoritePinSeeds[$0.id]
            )
        }
        mapView.addAnnotations(newAnnotations)
        applyFavoritePinVisibility(on: mapView)
        refreshVisibleFavoriteWeather(on: mapView)
    }

    func scheduleSamplesRefresh() {
        guard networkEnabled else { return }
        if let last = samplesLastFetchedAt,
           Date().timeIntervalSince(last) < overlayRefreshInterval
        {
            return
        }

        samplesTask?.cancel()
        samplesTask = Task { [weak self] in
            guard let self else { return }
            guard !Task.isCancelled else { return }
            do {
                let resp = try await weatherService.fetchTemperatureSamples()
                guard !Task.isCancelled else { return }
                samplesLastFetchedAt = Date()
                cachedSamples = resp
                samplesByHour[snapToStep(Date())] = resp
                if isAtLiveNow(selectedTime) {
                    applyMetalFrame(from: resp)
                }
            } catch {
                // Keep previous samples on fetch errors.
            }
        }
    }

    func setSelectedTime(_ date: Date) {
        let snapped = snapToStep(date)
        selectedTime = snapped
        applySelectedTime()
    }

    func togglePlayback() {
        if isPlaying {
            stopPlayback()
        } else {
            startPlayback()
        }
    }

    func prefetchTimeline() {
        guard networkEnabled else { return }
        let buckets = scrubberStepBuckets()
        let now = snapToStep(Date())
        // Fan out from "now" so the visible frame loads first.
        let ordered = buckets.sorted {
            abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now))
        }
        let validBuckets = Set(buckets)
        switch selectedLayer {
        case .temperature:
            prefetchTask?.cancel()
            samplesByHour = samplesByHour.filter { validBuckets.contains($0.key) }
            prefetchTask = Task { [weak self] in
                for bucket in ordered {
                    if Task.isCancelled { return }
                    guard let self else { return }
                    if samplesByHour[bucket] != nil { continue }
                    if inflightSampleHours.contains(bucket) { continue }
                    await fetchSamples(for: bucket)
                }
            }
        case .precipitation, .precipitation24h, .aurora, .airQuality:
            precipPrefetchTask?.cancel()
            precipImagesByHour = precipImagesByHour.filter { validBuckets.contains($0.key) }
            precipPrefetchTask = Task { [weak self] in
                for bucket in ordered {
                    if Task.isCancelled { return }
                    guard let self else { return }
                    if precipImagesByHour[bucket] != nil { continue }
                    if inflightPrecipHours.contains(bucket) { continue }
                    await fetchPrecipFrame(for: bucket)
                }
            }
        case .warnings:
            break
        }
    }

    private func applySelectedTime() {
        let snapped = snapToStep(selectedTime)
        switch selectedLayer {
        case .temperature:
            if let cached = samplesByHour[snapped] {
                applyMetalFrame(from: cached)
                return
            }
            guard networkEnabled else { return }
            Task { [weak self] in
                guard let self else { return }
                await fetchSamples(for: snapped)
            }
        case .precipitation, .precipitation24h, .aurora, .airQuality:
            invalidatePrecipFramesIfRampChanged()
            if let cached = precipImagesByHour[snapped] {
                applyPrecipFrame(cached)
                return
            }
            guard networkEnabled else { return }
            Task { [weak self] in
                guard let self else { return }
                await fetchPrecipFrame(for: snapped)
            }
        case .warnings:
            applyWarnings()
        }
    }

    private func refreshWarnings() {
        guard networkEnabled else { return }
        if let last = warningsFetchedAt, Date().timeIntervalSince(last) < overlayRefreshInterval {
            return
        }
        warningsTask?.cancel()
        if warningsMap == nil, warningsStatus != .loading {
            warningsStatus = .loading
        }
        warningsTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await weatherService.fetchWarningsMap()
                guard !Task.isCancelled else { return }
                warningsMap = response
                warningsFetchedAt = Date()
                if warningsStatus != .loaded {
                    warningsStatus = .loaded
                }
                applyWarnings()
            } catch {
                // Keep the previous warnings on fetch errors.
                if !Task.isCancelled, warningsMap == nil {
                    warningsStatus = .unavailable
                }
            }
        }
    }

    /// Draws the areas of the warnings in force at the selected time. The
    /// overlays are rebuilt only when that set of warnings changes.
    private func applyWarnings() {
        guard let mapView, selectedLayer == .warnings else { return }
        let start = snapToStep(selectedTime)
        let active = warningsMap?.warnings.filter { $0.isInEffect(from: start, for: scrubberStepSeconds) } ?? []
        let existing = mapView.overlays.filter(WarningsMapOverlay.isWarningOverlay)
        if active == warningsAtSelectedTime, !existing.isEmpty || active.isEmpty {
            return
        }
        warningsAtSelectedTime = active
        mapView.removeOverlays(existing)
        mapView.addOverlays(WarningsMapOverlay.overlays(for: active), level: .aboveRoads)
    }

    private func fetchSamples(for hour: Date) async {
        if inflightSampleHours.contains(hour) { return }
        inflightSampleHours.insert(hour)
        defer { inflightSampleHours.remove(hour) }
        do {
            let at: Date? = isAtLiveNow(hour) ? nil : hour
            let resp = try await weatherService.fetchTemperatureSamples(at: at)
            guard !Task.isCancelled else { return }
            samplesByHour[hour] = resp
            if snapToStep(selectedTime) == hour {
                applyMetalFrame(from: resp)
            }
        } catch {
            // Keep previous frames on fetch errors; user can retry by scrubbing.
        }
    }

    // Rendered precip frames bake the ramp in; when the Settings style changes,
    // drop them so scrubbing re-renders instead of mixing styles.
    @ObservationIgnored private var renderedPrecipRamp = MapRampStyle.load()

    private func invalidatePrecipFramesIfRampChanged() {
        let ramp = MapRampStyle.load()
        guard ramp != renderedPrecipRamp else { return }
        renderedPrecipRamp = ramp
        precipPrefetchTask?.cancel()
        precipImagesByHour.removeAll()
    }

    // The grid field for the active layer and ramp, selecting the Metal
    // fragment (smooth gradient vs stepped classes).
    private var precipGridField: GridField {
        let stepped = MapRampStyle.load() == .stepped
        if selectedLayer == .aurora {
            return stepped ? .auroraStepped : .aurora
        }
        if selectedLayer == .airQuality {
            return stepped ? .airQualityStepped : .airQuality
        }
        return stepped ? .precipitationStepped : .precipitation
    }

    private func fetchPrecipFrame(for hour: Date) async {
        invalidatePrecipFramesIfRampChanged()
        if inflightPrecipHours.contains(hour) { return }
        inflightPrecipHours.insert(hour)
        defer { inflightPrecipHours.remove(hour) }
        let layer = selectedLayer
        do {
            let target: Date? = isAtLiveNow(hour) ? nil : hour
            let grid: TemperatureGrid?
            let dataTime: Date
            var stations: [AirQualityMapStation] = []
            switch layer {
            case .precipitation24h:
                let response = try await fetchPrecipForecastGrid(time: target)
                (grid, dataTime) = (response.grid, response.dataTime)
            case .aurora:
                let response = try await weatherService.fetchAuroraMap()
                (grid, dataTime) = (response.grid, response.dataTime)
            case .airQuality:
                let response = try await weatherService.fetchAirQualityMap(time: target)
                (grid, dataTime, stations) = (response.grid, response.dataTime, response.stations)
            default:
                let response = try await fetchNearTermPrecipGrid(time: target)
                (grid, dataTime) = (response.grid, response.dataTime)
            }
            guard !Task.isCancelled, selectedLayer == layer, var frame = renderPrecipGridFrame(grid, dataTime: dataTime) else { return }
            frame.clipsToFinland = layer == .aurora || layer == .airQuality
            frame.stations = stations
            precipImagesByHour[hour] = frame
            let snappedSelected = snapToStep(selectedTime)
            if snappedSelected == hour, selectedLayer.usesGridFrames {
                applyPrecipFrame(frame)
            } else if selectedLayer.usesGridFrames,
                      let mapView,
                      mapView.overlays.compactMap({ $0 as? TemperatureImageOverlay }).isEmpty {
                // No exact frame for the selected step yet (e.g. it 502'd).
                // Show this frame as a placeholder so the map isn't blank.
                applyPrecipFrame(frame)
            }
        } catch {
            // Keep previous frames; user can retry by scrubbing.
        }
    }

    // Near-term scrubber frame: past/now frames come from the radar
    // observation grid, future frames from the extrapolation nowcast grid;
    // both render client-side like the 24h forecast.
    private func fetchNearTermPrecipGrid(time: Date?) async throws -> PrecipitationForecastResponse {
        let isPastOrNow = time == nil || time! <= Date()
        return try await (isPastOrNow
            ? fetchPrecipObservedGrid(time: time)
            : fetchPrecipNowcastGrid(time: time))
    }

    // Radar observation grid (5-min frames).
    private func fetchPrecipObservedGrid(time: Date?) async throws -> PrecipitationForecastResponse {
        try await weatherService.fetchPrecipitationObservedGrid(
            bbox: precipGridBBox,
            width: overlaySize,
            height: overlaySize,
            time: time
        )
    }

    // Radar-extrapolation nowcast grid (5-min future frames).
    private func fetchPrecipNowcastGrid(time: Date?) async throws -> PrecipitationForecastResponse {
        try await weatherService.fetchPrecipitationNowcastGrid(
            bbox: precipGridBBox,
            width: overlaySize,
            height: overlaySize,
            time: time
        )
    }

    // 24h (Harmonie) forecast: the GRIB raster.
    private func fetchPrecipForecastGrid(time: Date?) async throws -> PrecipitationForecastResponse {
        try await weatherService.fetchPrecipitationForecastGrid(
            bbox: precipGridBBox,
            width: overlaySize,
            height: overlaySize,
            time: time
        )
    }

    // Renders a precipitation, aurora or air quality grid through the Metal
    // texture path (bilinear, like the temperature grid overlay) with the
    // selected layer's ramp.
    private func renderPrecipGridFrame(_ grid: TemperatureGrid?, dataTime: Date) -> PrecipFrame? {
        guard let renderer = metalRenderer,
              let grid,
              renderer.setGrid(grid, field: precipGridField),
              let image = renderer.renderImage(
                  bounds: MercatorBounds.finland,
                  width: overlaySize,
                  height: overlaySize
              )
        else { return nil }
        return PrecipFrame(image: image, dataTime: dataTime, bbox: .finland)
    }

    private func applyPrecipFrame(_ frame: PrecipFrame) {
        guard selectedLayer.usesGridFrames else { return }
        guard let mapView else { return }
        meta = OverlayMeta(dataTime: frame.dataTime, minTemp: nil, maxTemp: nil)
        applyOverlay(image: frame.image, bbox: frame.bbox, clipsToFinland: frame.clipsToFinland, on: mapView)
        if selectedLayer == .airQuality {
            applyAirQualityStations(frame.stations, on: mapView)
        }
    }

    /// Shows the stations of the frame, updating the dots already on the map
    /// in place so scrubbing does not flicker.
    private func applyAirQualityStations(_ stations: [AirQualityMapStation], on mapView: MKMapView) {
        let existing = Dictionary(
            mapView.airQualityStationAnnotations.map { ($0.fmisid, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let wanted = Set(stations.map(\.fmisid))
        let stale = existing.values.filter { !wanted.contains($0.fmisid) }
        if !stale.isEmpty {
            mapView.removeAnnotations(stale)
        }
        var added: [AirQualityStationAnnotation] = []
        for station in stations {
            guard let annotation = existing[station.fmisid] else {
                added.append(AirQualityStationAnnotation(station: station))
                continue
            }
            annotation.update(from: station)
            (mapView.view(for: annotation) as? AirQualityStationAnnotationView)?.configure(with: annotation)
        }
        if !added.isEmpty {
            mapView.addAnnotations(added)
        }
    }

    private func applyMetalFrame(from response: TemperatureSamplesResponse) {
        cachedSamples = response
        updateMetalOverlayCache(from: response)
        meta = OverlayMeta(
            dataTime: response.dataTime,
            minTemp: response.minTemp,
            maxTemp: response.maxTemp
        )
        if let seed = cachedMetalOverlaySeed, let mapView {
            applyOverlay(image: seed.image, bbox: seed.bbox, clipsToFinland: true, on: mapView)
        }
    }

    private func startPlayback() {
        guard !isPlaying, selectedLayer.hasTimeline else { return }
        isPlaying = true
        prefetchTimeline()
        playbackTask?.cancel()
        let intervalNs = UInt64(playbackInterval * 1_000_000_000)
        playbackTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNs)
                if Task.isCancelled { return }
                guard let self else { return }
                if !self.isPlaying { return }
                self.advancePlaybackOneStep()
            }
        }
    }

    private func stopPlayback() {
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
    }

    private func advancePlaybackOneStep() {
        let buckets = scrubberStepBuckets()
        guard !buckets.isEmpty else { return }
        let snapped = snapToStep(selectedTime)
        let nextIndex: Int
        if let current = buckets.firstIndex(of: snapped) {
            nextIndex = (current + 1) % buckets.count
        } else {
            nextIndex = 0
        }
        setSelectedTime(buckets[nextIndex])
    }

    private func scrubberStepBuckets() -> [Date] {
        let step = scrubberStepSeconds
        let now = snapToStep(Date())
        let past = scrubberPastSteps
        let future = scrubberFutureSteps
        var buckets: [Date] = []
        buckets.reserveCapacity(past + future + 1)
        for offset in -past...future {
            buckets.append(now.addingTimeInterval(TimeInterval(offset) * step))
        }
        return buckets
    }

    private func isAtLiveNow(_ date: Date) -> Bool {
        snapToStep(date) == snapToStep(Date())
    }

    /// Snap a date to the active layer's scrubber step (1h for temperature,
    /// 5min for precipitation). Used as the cache key for both samples and
    /// precipitation frames.
    func snapToStep(_ date: Date) -> Date {
        Self.snap(date, toSeconds: scrubberStepSeconds)
    }

    static func snap(_ date: Date, toSeconds interval: TimeInterval) -> Date {
        // Floor (not nearest) so "live now" always lands on the most recent
        // completed step. For precipitation that means we ask for the most
        // recently published observation rather than a 5-min mark in the
        // future, which would load a nowcast frame.
        let floored = (date.timeIntervalSince1970 / interval).rounded(.down) * interval
        return Date(timeIntervalSince1970: floored)
    }

    private func kickOffRefreshForCurrentState() {
        guard mapView != nil else { return }
        switch selectedLayer {
        case .temperature:
            scheduleSamplesRefresh()
        case .precipitation, .precipitation24h, .aurora, .airQuality:
            // Drive the same prefetch that scrubbing uses, ordered closest-to-now,
            // so the visible frame loads first and the rest of the timeline streams in.
            let now = snapToStep(Date())
            if let cached = precipImagesByHour[now] {
                applyPrecipFrame(cached)
            }
            prefetchTimeline()
        case .warnings:
            refreshWarnings()
        }
    }

    private func applyVisibilityForCurrentState() {
        guard let mapView else { return }
        // Always start by clearing any previous overlay so we never stack a
        // temperature tile under a precipitation tile or vice versa.
        let existing = mapView.overlays.compactMap { $0 as? TemperatureImageOverlay }
        if !existing.isEmpty {
            mapView.removeOverlays(existing)
        }
        if selectedLayer != .airQuality {
            let stations = mapView.airQualityStationAnnotations
            if !stations.isEmpty {
                mapView.removeAnnotations(stations)
            }
        }
        if selectedLayer != .warnings {
            mapView.removeOverlays(mapView.overlays.filter(WarningsMapOverlay.isWarningOverlay))
            warningsAtSelectedTime = []
            tappedWarnings = nil
        }
        switch selectedLayer {
        case .temperature:
            if let seed = cachedMetalOverlaySeed {
                applyOverlay(image: seed.image, bbox: seed.bbox, clipsToFinland: true, on: mapView)
            } else if let cachedSamples {
                updateMetalOverlayCache(from: cachedSamples)
                if let seed = cachedMetalOverlaySeed {
                    applyOverlay(image: seed.image, bbox: seed.bbox, clipsToFinland: true, on: mapView)
                }
            }
        case .precipitation, .precipitation24h, .aurora, .airQuality:
            let hour = snapToStep(selectedTime)
            if let cached = precipImagesByHour[hour] {
                applyPrecipFrame(cached)
            }
        case .warnings:
            applyWarnings()
        }
    }

    private func updateMetalOverlayCache(from response: TemperatureSamplesResponse) {
        guard let renderer = metalRenderer else { return }
        // Forecast frames carry the dense GRIB raster (texture bilinear); station
        // fallbacks (now/past) carry irregular samples (point IDW).
        let stepped = MapRampStyle.load() == .stepped
        if let grid = response.grid {
            renderer.setGrid(grid, field: stepped ? .temperatureStepped : .temperature)
        } else {
            renderer.setSamples(response.samples, stepped: stepped)
        }
        guard let image = renderer.renderImage(
            bounds: MercatorBounds.finland,
            width: overlaySize,
            height: overlaySize
        ) else { return }
        cachedMetalOverlaySeed = OverlaySeed(image: image, bbox: .finland)
    }

    private func startPreviewWeatherFetch(
        for annotation: PreviewPinAnnotation,
        on mapView: MKMapView
    ) {
        previewWeatherTask = Task { [weak self, weak mapView] in
            guard let self else { return }
            do {
                let response = try await self.weatherStore.load(annotation.coordinate).weather
                guard let mapView = activePreviewMapView(for: annotation, mapView: mapView) else { return }

                annotation.weather = PreviewWeather.from(response: response)
                annotation.loadState = .loaded
                refreshPreviewView(for: annotation, on: mapView)
            } catch WeatherError.httpStatus(404, _) {
                guard let mapView = activePreviewMapView(for: annotation, mapView: mapView) else { return }
                self.dismissPreview(on: mapView)
            } catch {
                guard let mapView = activePreviewMapView(for: annotation, mapView: mapView) else { return }
                annotation.loadState = .failed
                refreshPreviewView(for: annotation, on: mapView)
            }
        }
    }

    private func startPreviewGeocode(
        for annotation: PreviewPinAnnotation,
        on mapView: MKMapView
    ) {
        let location = CLLocation(
            latitude: annotation.coordinate.latitude,
            longitude: annotation.coordinate.longitude
        )
        previewGeocodeTask = Task { [weak self, weak mapView] in
            guard let self else { return }
            let mapItems: [MKMapItem]
            if let request = MKReverseGeocodingRequest(location: location) {
                mapItems = (try? await request.mapItems) ?? []
            } else {
                mapItems = []
            }
            guard let mapView = activePreviewMapView(for: annotation, mapView: mapView) else { return }

            let resolved = mapItems.first?.areaName
            annotation.placeName = resolved ?? formatFallbackPlaceName(annotation.coordinate)
            refreshPreviewView(for: annotation, on: mapView)
        }
    }

    private func refreshVisibleFavoriteWeather(on mapView: MKMapView) {
        guard networkEnabled else {
            cancelFavoriteWeatherTasks(except: [])
            return
        }
        if !areFavoritePinsVisible(on: mapView) {
            cancelFavoriteWeatherTasks(except: [])
            return
        }

        let visible = mapView.favoritePinAnnotations
            .filter { mapView.visibleMapRect.contains(MKMapPoint($0.coordinate)) }
        let visibleIDs = Set(visible.map(\.id))

        cancelFavoriteWeatherTasks(except: visibleIDs)

        for annotation in visible {
            if let entry = weatherStore.entry(for: annotation.coordinate), entry.isFresh {
                apply(weather: FavoritePinWeather.from(response: entry.weather), to: annotation, on: mapView)
                continue
            }

            if favoriteWeatherTasks[annotation.id] != nil {
                continue
            }
            startVisibleFavoriteWeatherFetch(id: annotation.id, coordinate: annotation.coordinate)
        }
    }

    private func startVisibleFavoriteWeatherFetch(id: UUID, coordinate: CLLocationCoordinate2D) {
        favoriteWeatherTasks[id] = Task { [weak self] in
            guard let self else { return }
            defer { self.favoriteWeatherTasks[id] = nil }

            do {
                let response = try await weatherStore.load(coordinate).weather
                guard !Task.isCancelled else { return }

                let weather = FavoritePinWeather.from(response: response)

                guard let mapView else { return }
                guard let annotation = mapView.favoritePinAnnotation(id: id) else {
                    return
                }
                apply(weather: weather, to: annotation, on: mapView)
            } catch {
                // Keep previous cached weather on failures.
            }
        }
    }

    private func apply(weather: FavoritePinWeather, to annotation: FavoritePinAnnotation, on mapView: MKMapView) {
        annotation.weather = weather
        refreshFavoriteView(for: annotation, on: mapView)
    }

    private func areFavoritePinsVisible(on mapView: MKMapView) -> Bool {
        mapView.region.span.latitudeDelta <= favoritePinsMaxLatitudeDelta
    }

    private func applyFavoritePinVisibility(on mapView: MKMapView) {
        let visible = areFavoritePinsVisible(on: mapView)
        for annotation in mapView.favoritePinAnnotations {
            annotation.isVisibleAtCurrentZoom = visible
            refreshFavoriteView(for: annotation, on: mapView)
        }
    }

    private func cancelFavoriteWeatherTasks(except retainedIDs: Set<UUID>) {
        for id in Array(favoriteWeatherTasks.keys) where !retainedIDs.contains(id) {
            favoriteWeatherTasks[id]?.cancel()
            favoriteWeatherTasks[id] = nil
        }
    }

    private func cancelPreviewTasks() {
        previewWeatherTask?.cancel()
        previewGeocodeTask?.cancel()
        previewWeatherTask = nil
        previewGeocodeTask = nil
    }

    private func removePreviewAnnotation(from mapView: MKMapView) {
        if let previewAnnotation {
            mapView.removeAnnotation(previewAnnotation)
        }
        previewAnnotation = nil
    }

    private func activePreviewMapView(
        for annotation: PreviewPinAnnotation,
        mapView: MKMapView?
    ) -> MKMapView? {
        guard !Task.isCancelled, let mapView else { return nil }
        guard previewAnnotation === annotation else { return nil }
        return mapView
    }

    private func refreshFavoriteView(for annotation: FavoritePinAnnotation, on mapView: MKMapView) {
        mapView.bubbleView(for: annotation)?.configureFavorite(with: annotation)
    }

    private func refreshPreviewView(for annotation: PreviewPinAnnotation, on mapView: MKMapView) {
        mapView.bubbleView(for: annotation)?.configurePreview(with: annotation)
    }

    private func applyOverlay(
        image: CGImage,
        bbox: MapBBox,
        clipsToFinland: Bool = false,
        on mapView: MKMapView
    ) {
        let existing = mapView.overlays.compactMap { $0 as? TemperatureImageOverlay }
        if let current = existing.first(where: { $0.bbox == bbox && $0.clipsToFinland == clipsToFinland }) {
            current.image = image
            if let renderer = mapView.renderer(for: current) {
                renderer.setNeedsDisplay()
            }
            // Drop any other stale overlays (different bbox or clip).
            let stale = existing.filter { $0 !== current }
            if !stale.isEmpty {
                mapView.removeOverlays(stale)
            }
            return
        }
        let new = TemperatureImageOverlay(bbox: bbox, image: image, clipsToFinland: clipsToFinland)
        mapView.addOverlay(new, level: .aboveRoads)
        if !existing.isEmpty {
            mapView.removeOverlays(existing)
        }
    }

    private func applyInitialRegion(on mapView: MKMapView) {
        if let coordinate = preferredCenter {
            mapView.setRegion(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 1.2, longitudeDelta: 1.2)
                ),
                animated: false
            )
            didCenterOnPreferredLocation = true
        } else {
            mapView.setRegion(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: 64.9, longitude: 25.5),
                    span: MKCoordinateSpan(latitudeDelta: 9.0, longitudeDelta: 11.0)
                ),
                animated: false
            )
            didCenterOnPreferredLocation = false
        }
    }
}
