import CoreLocation
import SwiftUI

struct WeatherPageView: View {
    let location: WeatherLocation
    let pageID: WeatherPageID
    let pager: WeatherPagerModel
    let locationService: LocationService
    let weatherStore: WeatherStore
    let disableAutoLoad: Bool

    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.weatherRefreshRequest) private var refreshRequest
    @State private var detailPopoverPresented = false
    #endif

    @State private var displayedKey: WeatherStore.Key?
    @State private var climateNormals: ClimateNormalsResponse?
    @State private var dailyClimateNormals: DailyClimateNormalsResponse?
    @State private var aurora: AuroraResponse?
    @State private var warnings: WarningsResponse?
    @State private var airQuality: AirQualityResponse?
    @State private var extrasKey: LoadKey?
    @State private var isLoading = false
    @State private var loadedKey: LoadKey?
    @State private var inFlightKey: LoadKey?
    @State private var errorMessage: String?
    @State private var selectedDay: DailyForecast?
    @State private var hourlyWindow: [HourlyForecast]?
    @State private var observedVisibility: ObservedVisibility?
    @State private var detailSheet: DetailSheet?

    private enum DetailSheet: String, Identifiable {
        case feelsLike
        case wind
        case precipitation
        case visibility
        case humidity

        var id: Self { self }
    }

    private static let forecastStaleAfter: TimeInterval = 6 * 3600

    private struct LoadKey: Hashable {
        let lat: Int
        let lon: Int

        init(_ coordinate: CLLocationCoordinate2D) {
            lat = Int((coordinate.latitude * 100).rounded())
            lon = Int((coordinate.longitude * 100).rounded())
        }
    }

    init(
        location: WeatherLocation,
        pageID: WeatherPageID,
        pager: WeatherPagerModel,
        locationService: LocationService,
        weatherStore: WeatherStore,
        disableAutoLoad: Bool = false
    ) {
        self.location = location
        self.pageID = pageID
        self.pager = pager
        self.locationService = locationService
        self.weatherStore = weatherStore
        self.disableAutoLoad = disableAutoLoad
        let initialCoordinate: CLLocationCoordinate2D? = switch location {
        case .gps: locationService.coordinate
        case .favorite(let f): f.coordinate
        }
        self._displayedKey = State(initialValue: initialCoordinate.map(WeatherStore.Key.init))
    }

    private var entry: WeatherStore.Entry? {
        displayedKey.flatMap(weatherStore.entry(for:))
    }

    private var weather: WeatherResponse? {
        entry?.weather
    }

    private var lastUpdated: Date? {
        entry.flatMap { $0.isSavedCopy ? nil : $0.fetchedAt }
    }

    // MARK: - Computed coordinate/name/elevation

    private var coordinate: CLLocationCoordinate2D? {
        switch location {
        case .gps: return locationService.coordinate
        case .favorite(let f): return f.coordinate
        }
    }

    private var locationAccessOff: Bool {
        #if os(macOS)
        locationService.isAuthorizationKnown && !locationService.isAuthorized
        #else
        locationService.isDenied
        #endif
    }

    private var locationName: String? {
        switch location {
        case .gps: return locationService.placeName
        case .favorite(let f): return f.name
        }
    }

    private var elevationMeters: Double? {
        switch location {
        case .gps: return locationService.altitudeMeters
        case .favorite: return nil
        }
    }

    private var loadKey: LoadKey? {
        coordinate.map(LoadKey.init)
    }

    // MARK: - Scene

    private var currentScene: WeatherScene {
        guard let coordinate else {
            return WeatherSymbols.scene(for: weather)
        }
        let placeTimeZone = weather?.resolvedTimeZone ?? TimeZone(identifier: "Europe/Helsinki")!
        return WeatherSymbols.scene(
            for: weather,
            coordinate: coordinate,
            date: .now,
            timeZone: placeTimeZone,
            elevationMeters: elevationMeters ?? 0
        )
    }

    private func backgroundState(scene: WeatherScene) -> WeatherBackgroundState? {
        guard let weather else { return nil }
        let nextHour = weather.hourlyForecast.first
        return WeatherBackgroundState(
            scene: scene,
            precipitation1h: nextHour?.precipitation1h,
            cloudCover: weather.current.resolvedCloudCover,
            windSpeed: weather.current.resolvedWindSpeed ?? nextHour?.windSpeed,
            windDirection: weather.current.resolvedWindDirection ?? nextHour?.windDirection
        )
    }

    // MARK: - Body

    var body: some View {
        let scene = currentScene
        ScrollView {
            VStack(spacing: 8) {
                if let weather, let coordinate {
                    headerSection(weather, scene: scene)
                    #if os(macOS)
                    WeatherTileLayout {
                        warningsCard(weather).weatherTile(.warnings)
                        hourlyCard(weather, coordinate: coordinate).weatherTile(.hourly)
                        CurrentConditionsCard(current: weather.current).weatherTile(.conditions)
                        dailyForecastSection(weather.dailyForecast, note: forecastNote(weather)).weatherTile(.daily)
                        feelsLikeCard(weather).weatherTile(.feelsLike)
                        uvIndexCard(weather).weatherTile(.uvIndex)
                        windCard(weather).weatherTile(.wind)
                        sunriseCard(weather, coordinate: coordinate).weatherTile(.sunrise)
                        precipitationCard(weather).weatherTile(.precipitation)
                        precipitationMapCard(weather, coordinate: coordinate).weatherTile(.precipitationMap)
                        visibilityCard(weather).weatherTile(.visibility)
                        humidityCard(weather).weatherTile(.humidity)
                        airQualityCard(weather).weatherTile(.airQuality)
                        moonPhaseCard(weather, coordinate: coordinate).weatherTile(.moon)
                        auroraCard(weather).weatherTile(.aurora)
                        normalsCard(weather).weatherTile(.normals)
                    }
                    #else
                    stackedCards(weather, coordinate: coordinate)
                    #endif
                    Text(observedCaption(weather))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if isLoading {
                    ProgressView("Loading weather...")
                        .tint(.primary)
                        .foregroundStyle(.primary)
                        .padding(.top, 100)
                } else if coordinate == nil {
                    LocationUnavailableView(
                        isDenied: locationAccessOff,
                        didFail: locationService.lastFixFailed
                    )
                } else {
                    ContentUnavailableView(
                        "No Weather Data",
                        systemImage: "cloud",
                        description: Text(errorMessage ?? PlatformText.refreshHint)
                    )
                }
            }
            #if os(iOS)
            .padding()
            #else
            .padding(TileMetrics.pagePadding)
            .frame(maxWidth: TileMetrics.maxPageWidth)
            .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
            #endif
        }
        #if os(macOS)
        .onChange(of: refreshRequest) {
            guard !disableAutoLoad else { return }
            Task { await refresh(reload: true) }
        }
        #endif
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y
        } action: { _, newValue in
            pager.offsets[pageID] = newValue
        }
        .scrollBounceBehavior(.always)
        #if os(macOS)
        .scrollDisabled(detailPopoverPresented)
        .onPreferenceChange(DetailPopoverPresentedKey.self) { detailPopoverPresented = $0 }
        #endif
        .refreshable {
            await Task { await refresh(reload: true) }.value
        }
        #if os(iOS)
        .coversWeatherBackground(selectedDay != nil || detailSheet != nil)
        .sheet(item: $selectedDay) { day in
            NavigationStack { dayDetail(day) }
        }
        .sheet(item: $detailSheet) { sheet in
            NavigationStack { detail(sheet) }
        }
        #endif
        .onScrollVisibilityChange(threshold: 0.5) { visible in
            guard visible, !disableAutoLoad, weather == nil, errorMessage != nil, inFlightKey == nil else { return }
            Task { await refresh(reload: false) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !disableAutoLoad, inFlightKey == nil, isStale else { return }
            Task { await refresh(reload: false) }
        }
        .onChange(of: backgroundState(scene: scene), initial: true) { _, state in pager.backgrounds[pageID] = state }
        .task {
            guard case .gps = location, !disableAutoLoad else { return }
            locationService.requestAuthorizationIfNeeded()
        }
        .task(id: loadKey) {
            guard !disableAutoLoad, let coordinate else { return }
            if loadedKey == loadKey, !isStale { return }
            await fetchWeather(coord: coordinate, reload: false)
        }
    }

    // MARK: - Details

    @ViewBuilder
    private func dayDetail(_ day: DailyForecast) -> some View {
        if let weather, let coordinate {
            DayDetailView(
                details: DayDetail.build(
                    days: weather.dailyForecast,
                    hours: hourlyWindow ?? weather.hourlyForecast,
                    timeZone: weather.resolvedTimeZone
                ),
                initialDate: day.date,
                isLoadingHours: hourlyWindow == nil,
                coordinate: coordinate,
                elevationMeters: elevationMeters ?? 0
            )
            .task { await loadHourlyWindow(coord: coordinate) }
        }
    }

    @ViewBuilder
    private func detail(_ sheet: DetailSheet) -> some View {
        if let weather, let coordinate {
            let details = DayDetail.build(
                days: weather.dailyForecast,
                hours: hourlyWindow ?? weather.hourlyForecast,
                timeZone: weather.resolvedTimeZone
            )
            Group {
                switch sheet {
                case .feelsLike:
                    FeelsLikeDetailView(
                        details: details,
                        current: weather.current,
                        isLoadingHours: hourlyWindow == nil,
                        coordinate: coordinate,
                        elevationMeters: elevationMeters ?? 0
                    )
                case .wind:
                    WindDetailView(
                        details: details,
                        current: weather.current,
                        isLoadingHours: hourlyWindow == nil
                    )
                case .precipitation:
                    PrecipitationDetailView(
                        details: details,
                        isLoadingHours: hourlyWindow == nil
                    )
                case .visibility:
                    VisibilityDetailView(
                        details: details,
                        current: weather.current,
                        observed: observedVisibility,
                        isLoadingHours: hourlyWindow == nil
                    )
                case .humidity:
                    HumidityDetailView(
                        details: details,
                        current: weather.current,
                        isLoadingHours: hourlyWindow == nil
                    )
                }
            }
            .task { await loadHourlyWindow(coord: coordinate) }
        }
    }

    private func detailBinding(_ sheet: DetailSheet) -> Binding<Bool> {
        Binding(
            get: { detailSheet == sheet },
            set: { if !$0, detailSheet == sheet { detailSheet = nil } }
        )
    }

    private func dayBinding(_ day: DailyForecast) -> Binding<Bool> {
        Binding(
            get: { selectedDay?.id == day.id },
            set: { if !$0, selectedDay?.id == day.id { selectedDay = nil } }
        )
    }

    // MARK: - Cards

    #if os(iOS)
    @ViewBuilder
    private func stackedCards(_ weather: WeatherResponse, coordinate: CLLocationCoordinate2D) -> some View {
        warningsCard(weather)
        hourlyCard(weather, coordinate: coordinate)
        CurrentConditionsCard(current: weather.current)
        dailyForecastSection(weather.dailyForecast, note: forecastNote(weather))
        HStack(alignment: .top, spacing: 12) {
            feelsLikeCard(weather)
            uvIndexCard(weather)
        }
        windCard(weather)
        HStack(alignment: .top, spacing: 12) {
            sunriseCard(weather, coordinate: coordinate)
            precipitationCard(weather)
        }
        precipitationMapCard(weather, coordinate: coordinate)
        HStack(alignment: .top, spacing: 12) {
            visibilityCard(weather)
            humidityCard(weather)
        }
        airQualityCard(weather)
        moonPhaseCard(weather, coordinate: coordinate)
        auroraCard(weather)
        normalsCard(weather)
    }

    #endif

    @ViewBuilder
    private func hourlyCard(_ weather: WeatherResponse, coordinate: CLLocationCoordinate2D) -> some View {
        if !weather.hourlyForecast.isEmpty {
            HourlyForecastCard(
                hourly: weather.hourlyForecast,
                timeZone: weather.resolvedTimeZone,
                coordinate: coordinate,
                elevationMeters: elevationMeters ?? 0,
                note: forecastNote(weather),
                current: weather.current
            )
        }
    }

    private func feelsLikeCard(_ weather: WeatherResponse) -> some View {
        FeelsLikeCard(
            current: weather.current,
            onOpen: weather.hourlyForecast.isEmpty ? nil : { detailSheet = .feelsLike }
        )
        .detailPopover(isPresented: detailBinding(.feelsLike), title: "Feels Like", systemImage: "thermometer.medium") {
            detail(.feelsLike)
        }
    }

    private func uvIndexCard(_ weather: WeatherResponse) -> some View {
        UVIndexCard(
            uvIndex: weather.hourlyForecast.compactMap(\.uvCumulated).first
                ?? weather.dailyForecast.compactMap(\.uvIndexAvg).first,
            radiationGlobal: weather.current.resolvedRadiationGlobal
                ?? dailyResolvedRadiationGlobal(weather.dailyForecast),
            uvForecast: weather.uvForecast,
            timeZone: weather.resolvedTimeZone,
            days: weather.dailyForecast
        )
    }

    private func windCard(_ weather: WeatherResponse) -> some View {
        WindCard(
            current: weather.current,
            onOpen: weather.hourlyForecast.isEmpty ? nil : { detailSheet = .wind }
        )
        .detailPopover(isPresented: detailBinding(.wind), title: "Wind", systemImage: "wind") {
            detail(.wind)
        }
    }

    private func sunriseCard(_ weather: WeatherResponse, coordinate: CLLocationCoordinate2D) -> some View {
        SunriseCard(
            coordinate: coordinate,
            referenceDate: weather.current.observedAt,
            elevationMeters: elevationMeters,
            timeZone: weather.resolvedTimeZone,
            days: weather.dailyForecast
        )
    }

    private func precipitationCard(_ weather: WeatherResponse) -> some View {
        PrecipitationCard(
            forecasts: weather.dailyForecast,
            timeZone: weather.resolvedTimeZone,
            onOpen: weather.hourlyForecast.isEmpty ? nil : { detailSheet = .precipitation }
        )
        .detailPopover(isPresented: detailBinding(.precipitation), title: "Precipitation", systemImage: "drop.fill") {
            detail(.precipitation)
        }
    }

    private func precipitationMapCard(_ weather: WeatherResponse, coordinate: CLLocationCoordinate2D) -> some View {
        PrecipitationMapCard(
            coordinate: coordinate,
            weatherService: weatherStore.service,
            timeZone: weather.resolvedTimeZone,
            refreshToken: lastUpdated,
            disableAutoLoad: disableAutoLoad,
            onOpenMap: { pager.showingMap = true }
        )
    }

    private func visibilityCard(_ weather: WeatherResponse) -> some View {
        VisibilityCard(
            current: weather.current,
            onOpen: weather.hourlyForecast.isEmpty ? nil : { detailSheet = .visibility }
        )
        .detailPopover(isPresented: detailBinding(.visibility), title: "Visibility", systemImage: "eye") {
            detail(.visibility)
        }
    }

    private func humidityCard(_ weather: WeatherResponse) -> some View {
        HumidityCard(
            current: weather.current,
            onOpen: weather.hourlyForecast.isEmpty ? nil : { detailSheet = .humidity }
        )
        .detailPopover(isPresented: detailBinding(.humidity), title: "Humidity", systemImage: "humidity") {
            detail(.humidity)
        }
    }

    private func moonPhaseCard(_ weather: WeatherResponse, coordinate: CLLocationCoordinate2D) -> some View {
        MoonPhaseCard(
            coordinate: coordinate,
            referenceDate: weather.current.observedAt,
            timeZone: weather.resolvedTimeZone
        )
    }

    @ViewBuilder
    private func auroraCard(_ weather: WeatherResponse) -> some View {
        if let aurora, aurora.hasDarkness {
            AuroraCard(aurora: aurora, timeZone: weather.resolvedTimeZone)
        }
    }

    @ViewBuilder
    private func airQualityCard(_ weather: WeatherResponse) -> some View {
        if let airQuality {
            AirQualityCard(airQuality: airQuality, timeZone: weather.resolvedTimeZone)
        }
    }

    @ViewBuilder
    private func warningsCard(_ weather: WeatherResponse) -> some View {
        let now = Date()
        if let current = warnings?.current(at: now), !current.isEmpty {
            WarningsCard(warnings: current, timeZone: weather.resolvedTimeZone, now: now)
        }
    }

    @ViewBuilder
    private func normalsCard(_ weather: WeatherResponse) -> some View {
        if let dailyClimateNormals {
            DailyClimateNormalsCard(
                normals: dailyClimateNormals,
                currentTemp: weather.current.resolvedTemperature,
                currentFeelsLike: weather.current.resolvedFeelsLike,
                currentWind: weather.current.resolvedWindSpeed,
                currentHumidity: weather.current.resolvedHumidity,
                currentSnowDepth: weather.current.snowDepth,
                todayForecast: weather.dailyForecast.first,
                timeZone: weather.resolvedTimeZone
            )
        } else if let climateNormals {
            ClimateNormalsCard(
                normals: climateNormals,
                currentTemp: weather.current.resolvedTemperature,
                todayWeatherHigh: weather.dailyForecast.first?.high,
                todayWeatherLow: weather.dailyForecast.first?.low,
                timeZone: weather.resolvedTimeZone
            )
        }
    }

    // MARK: - Header

    #if os(macOS)
    private func headerSection(_ weather: WeatherResponse, scene: WeatherScene) -> some View {
        let primary: Color = scene.prefersLightForeground ? .white : .primary
        let secondary: Color = scene.prefersLightForeground ? .white.opacity(0.78) : .secondary
        let temperature = weather.current.resolvedTemperature ?? currentHourForecast(weather)?.temperature
        let today = weather.dailyForecast.first
        return VStack(spacing: 2) {
            if case .gps = location {
                Label("MY LOCATION", systemImage: "location.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(secondary)
            }
            Text(locationName ?? weather.station.name)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(primary)
            Text(temperature.map { "\($0.displayText())°" } ?? "--")
                .font(.system(size: 76, weight: .thin))
                .foregroundStyle(primary)
            if let condition = WeatherSymbols.conditionDescription(from: weather) {
                Text(condition)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(primary)
            }
            if let high = today?.high, let low = today?.low {
                Text("H:\(high.displayText())°  L:\(low.displayText())°")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(primary)
            }
            if weather.current.resolvedTemperature == nil, temperature != nil {
                Text("Forecast · no recent observation")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
            if entry?.isSavedCopy == true {
                Text("Offline · showing saved data")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
        }
        .padding(.top, 12)
    }
    #else
    private func headerSection(_ weather: WeatherResponse, scene: WeatherScene) -> some View {
        let primary: Color = scene.prefersLightForeground ? .white : .primary
        let secondary: Color = scene.prefersLightForeground ? .white.opacity(0.78) : .secondary
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                if case .gps = location {
                    Image(systemName: "location.fill")
                        .font(.subheadline)
                        .foregroundStyle(primary)
                }
                Text(locationName ?? weather.station.name)
                    .font(.title2)
                    .foregroundStyle(primary)
            }
            if let temp = weather.current.resolvedTemperature {
                Text("\(temp.displayText())°")
                    .font(.system(size: 92, weight: .light))
                    .foregroundStyle(primary)
            } else if let forecastTemp = currentHourForecast(weather)?.temperature {
                Text("\(forecastTemp.displayText())°")
                    .font(.system(size: 92, weight: .light))
                    .foregroundStyle(primary)
                Text("Forecast · no recent observation")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
            if let feelsLike = weather.current.resolvedFeelsLike {
                Text("Feels like \(feelsLike.displayText())°")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
            if entry?.isSavedCopy == true {
                Text("Offline · showing saved data")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
        }
        .padding(.top, 20)
    }
    #endif

    private func currentHourForecast(_ weather: WeatherResponse) -> HourlyForecast? {
        let now = Date()
        return weather.hourlyForecast.last { $0.time <= now } ?? weather.hourlyForecast.first
    }

    private func observedCaption(_ weather: WeatherResponse) -> String {
        let time = Self.timeWithDate(weather.current.observedAt, timeZone: weather.resolvedTimeZone)
        let km = weather.station.distanceKm
        let distance = km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km"
        return "Observed \(time) · \(weather.station.name), \(distance)"
    }

    private func forecastNote(_ weather: WeatherResponse) -> String? {
        guard let fetchedAt = weather.forecastFetchedAt,
              Date().timeIntervalSince(fetchedAt) > Self.forecastStaleAfter
        else { return nil }
        return "Forecast from \(Self.timeWithDate(fetchedAt, timeZone: weather.resolvedTimeZone))"
    }

    private static func timeWithDate(_ date: Date, timeZone: TimeZone) -> String {
        timeFormatter.timeZone = timeZone
        let time = timeFormatter.string(from: date)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: Date()) { return time }
        dayFormatter.timeZone = timeZone
        return "\(dayFormatter.string(from: date)), \(time)"
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    // MARK: - Daily section

    private func dailyForecastSection(_ forecasts: [DailyForecast], note: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("\(forecasts.count)-DAY FORECAST", systemImage: "calendar")
                Spacer()
                if let note {
                    Text(note)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.bottom, 8)
            ForEach(forecasts) { day in
                Button {
                    selectedDay = day
                } label: {
                    DailyForecastCard(
                        forecast: day,
                        overallLow: forecasts.compactMap(\.low).min() ?? 0,
                        overallHigh: forecasts.compactMap(\.high).max() ?? 0,
                        timeZone: weather?.resolvedTimeZone ?? TimeZone(identifier: "Europe/Helsinki")!
                    )
                    .contentShape(Rectangle())
                    #if os(macOS)
                    .frame(maxHeight: .infinity)
                    #endif
                }
                .buttonStyle(.plain)
                .detailPopover(isPresented: dayBinding(day), title: "Forecast", systemImage: "calendar") {
                    dayDetail(day)
                }
                if day.id != forecasts.last?.id {
                    #if os(macOS)
                    Divider().opacity(0.6)
                    #else
                    Divider().overlay(Color.primary.opacity(0.18))
                    #endif
                }
            }
        }
        .weatherCard()
    }

    // MARK: - Loading

    private var isStale: Bool {
        entry?.isFresh != true
    }

    private func refresh(reload: Bool) async {
        if case .gps = location {
            let fresh = await locationService.requestFreshLocation()
            guard let coord = fresh ?? locationService.coordinate else { return }
            await fetchWeather(coord: coord, reload: reload)
        } else if let coordinate {
            await fetchWeather(coord: coordinate, reload: reload)
        }
    }

    private func fetchWeather(coord: CLLocationCoordinate2D, reload: Bool) async {
        let key = LoadKey(coord)
        guard inFlightKey != key else { return }
        inFlightKey = key
        isLoading = weather == nil
        defer {
            if inFlightKey == key {
                inFlightKey = nil
                isLoading = false
            }
        }
        do {
            try await weatherStore.load(coord, reload: reload)
            guard inFlightKey == key else { return }
            displayedKey = WeatherStore.Key(coord)
            hourlyWindow = nil
            observedVisibility = nil
            errorMessage = nil
        } catch WeatherError.httpStatus(404, let message) {
            guard inFlightKey == key else { return }
            displayedKey = WeatherStore.Key(coord)
            loadedKey = nil
            dailyClimateNormals = nil
            climateNormals = nil
            aurora = nil
            warnings = nil
            airQuality = nil
            errorMessage = message ?? "No weather data for this location."
            return
        } catch {
            if (error as? WeatherError)?.isCancellation == true { return }
            if inFlightKey == key, weather == nil {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            return
        }
        let placeChanged = extrasKey != key
        extrasKey = key
        async let warningsLoad: Void = loadWarnings(coord: coord, key: key, placeChanged: placeChanged)
        async let airQualityLoad: Void = loadAirQuality(coord: coord, key: key, placeChanged: placeChanged)
        await loadNormals(coord: coord, key: key)
        await loadAurora(coord: coord, key: key, placeChanged: placeChanged)
        await warningsLoad
        await airQualityLoad
        if inFlightKey == key, !Task.isCancelled {
            loadedKey = key
        }
    }

    private func loadNormals(coord: CLLocationCoordinate2D, key: LoadKey) async {
        do {
            let daily = try await weatherStore.service.fetchDailyClimateNormals(lat: coord.latitude, lon: coord.longitude)
            guard inFlightKey == key else { return }
            dailyClimateNormals = daily
            climateNormals = nil
            return
        } catch WeatherError.httpStatus(404, _) {
            guard inFlightKey == key else { return }
            dailyClimateNormals = nil
        } catch {
            if dailyClimateNormals != nil { return }
        }
        do {
            let monthly = try await weatherStore.service.fetchClimateNormals(lat: coord.latitude, lon: coord.longitude)
            guard inFlightKey == key else { return }
            climateNormals = monthly
        } catch WeatherError.httpStatus(404, _) {
            guard inFlightKey == key else { return }
            climateNormals = nil
        } catch {}
    }

    private func loadAurora(coord: CLLocationCoordinate2D, key: LoadKey, placeChanged: Bool) async {
        do {
            let response = try await weatherStore.service.fetchAurora(lat: coord.latitude, lon: coord.longitude)
            guard inFlightKey == key else { return }
            aurora = response
        } catch WeatherError.httpStatus(404, _) {
            guard inFlightKey == key else { return }
            aurora = nil
        } catch {
            if placeChanged, inFlightKey == key { aurora = nil }
        }
    }

    private func loadWarnings(coord: CLLocationCoordinate2D, key: LoadKey, placeChanged: Bool) async {
        do {
            let response = try await weatherStore.service.fetchWarnings(lat: coord.latitude, lon: coord.longitude)
            guard inFlightKey == key else { return }
            warnings = response
        } catch WeatherError.httpStatus(404, _) {
            guard inFlightKey == key else { return }
            warnings = nil
        } catch {
            if placeChanged, inFlightKey == key { warnings = nil }
        }
    }

    private func loadAirQuality(coord: CLLocationCoordinate2D, key: LoadKey, placeChanged: Bool) async {
        do {
            let response = try await weatherStore.service.fetchAirQuality(lat: coord.latitude, lon: coord.longitude)
            guard inFlightKey == key else { return }
            airQuality = response
        } catch WeatherError.httpStatus(404, _), WeatherError.httpStatus(503, _) {
            guard inFlightKey == key else { return }
            airQuality = nil
        } catch {
            if placeChanged, inFlightKey == key { airQuality = nil }
        }
    }

    /// The full ten-day hourly window is fetched lazily the first time a day
    /// sheet opens and kept until the next weather refresh.
    private func loadHourlyWindow(coord: CLLocationCoordinate2D) async {
        guard hourlyWindow == nil else { return }
        do {
            let response = try await weatherStore.service.fetchHourlyForecast(lat: coord.latitude, lon: coord.longitude)
            hourlyWindow = response.hourlyForecast
            observedVisibility = response.observedVisibility
        } catch {
            hourlyWindow = weather?.hourlyForecast ?? []
        }
    }

    private func dailyResolvedRadiationGlobal(_ daily: [DailyForecast]) -> Double? {
        daily.compactMap(\.radiationGlobalAvg).first.map { max(0, $0) }
    }
}
// MARK: - Preview

enum PreviewData {
    static func makeHourly() -> [HourlyForecast] {
        let now = Date()
        let cal = Calendar.current
        var result: [HourlyForecast] = []
        for i in 0..<12 {
            let precip: Double = (i == 3 || i == 4) ? 0.2 : 0
            let uv: Double = (i > 5 && i < 10) ? 1.5 : 0
            result.append(HourlyForecast(
                time: cal.date(byAdding: .hour, value: i, to: now)!,
                temperature: 4.0 + Double(i) * 0.5,
                windSpeed: 3.2,
                windDirection: 210,
                humidity: 78,
                precipitation1h: precip,
                uvCumulated: uv,
                symbol: "2"
            ))
        }
        return result
    }

    static func makeFullDay() -> [HourlyForecast] {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        let start = calendar.startOfDay(for: Date())
        return (0..<24).map { i in
            let temp = 8 + 6 * sin(Double(i - 5) / 24 * .pi * 2)
            return HourlyForecast(
                time: calendar.date(byAdding: .hour, value: i, to: start)!,
                temperature: temp,
                feelsLike: temp - 2,
                windSpeed: 3 + Double(i % 5),
                windDirection: Double((i * 30) % 360),
                windGust: 6 + Double(i % 7),
                humidity: 70 + Double(i % 20),
                precipitation1h: (13...16).contains(i) ? Double(16 - i) * 0.6 : 0,
                pop: (12...17).contains(i) ? 60 : 5,
                cloudCover: (11...17).contains(i) ? 85 : 20,
                visibility: (13...16).contains(i) ? 6_000 : 20_000 + Double(i % 6) * 2_500,
                symbol: (13...16).contains(i) ? "38" : "2"
            )
        }
    }

    static func makeUVForecast() -> [UVPoint] {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        let start = calendar.startOfDay(for: Date())
        return (0..<48).map { i in
            let hour = i % 24
            let uv = hour >= 6 && hour <= 20 ? max(0, 6.5 * sin(Double(hour - 6) / 14 * .pi)) : 0
            return UVPoint(time: calendar.date(byAdding: .hour, value: i, to: start)!, uv: uv)
        }
    }

    static func makeDaily() -> [DailyForecast] {
        let now = Date()
        var cal = Calendar(identifier: .gregorian)
        let timeZone = TimeZone(identifier: "Europe/Helsinki")!
        cal.timeZone = timeZone
        let symbols = ["2", "1", "3", "21", "1", "2", "3"]
        var result: [DailyForecast] = []
        for i in 0..<7 {
            result.append(DailyForecast(
                date: APIDay.string(cal.date(byAdding: .day, value: i, to: now)!, in: timeZone),
                high: 6.0 + Double(i),
                low: -2.0 + Double(i),
                symbol: symbols[i],
                windSpeedAvg: 4.5,
                precipitationMm: i == 3 ? 2.5 : 0.1
            ))
        }
        return result
    }

    static func makeSample() -> WeatherResponse {
        let current = CurrentConditions(
            temperature: 5.2,
            feelsLike: 2.1,
            windSpeed: 3.8,
            windGust: 7.2,
            windDirection: 215,
            humidity: 82,
            dewPoint: 2.5,
            pressure: 1013.2,
            precipitation1h: 0,
            visibility: 32000,
            cloudCover: 50,
            observedAt: Date()
        )
        return WeatherResponse(
            station: StationInfo(name: "Helsinki Kaisaniemi", distanceKm: 1.2),
            current: current,
            hourlyForecast: makeHourly(),
            dailyForecast: makeDaily(),
            uvForecast: makeUVForecast(),
            timezone: "Europe/Helsinki"
        )
    }
}

#Preview {
    WeatherPageView(
        location: .favorite(.previewHelsinki),
        pageID: .favorite(FavoriteLocation.previewHelsinki.id),
        pager: WeatherPagerModel(),
        locationService: LocationService(),
        weatherStore: WeatherStore(seed: [(FavoriteLocation.previewHelsinki.coordinate, PreviewData.makeSample())]),
        disableAutoLoad: true
    )
}
