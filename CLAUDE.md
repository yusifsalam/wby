# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Environment

- **Go binary**: `/usr/local/go/bin/go` (not in default PATH)
- **Go module name**: `wby`
- **Go version**: 1.26.0
- **Swift**: 6.0, targeting iOS 26+
- **Database**: PostgreSQL 18 + PostGIS 3.6

## Build & Test Commands

```bash
# Go server
cd server && /usr/local/go/bin/go build ./cmd/server
cd server && /usr/local/go/bin/go test ./...                  # all tests
cd server && /usr/local/go/bin/go test ./internal/fmi -v       # parser tests (uses testdata/)
cd server && /usr/local/go/bin/go test ./internal/weather -v   # cache/service tests
cd server && /usr/local/go/bin/go test ./internal/store -v     # integration tests (requires DB)
cd server && /usr/local/go/bin/go test -run TestParseFoo ./internal/fmi  # single test

# Local dev (starts Postgres via Homebrew, applies migrations, runs server on :8080)
cd server && ./scripts/local-dev.sh up

# Production deploy: services join the shared `edge` network, no host ports.
cd server && docker compose -p wby -f docker-compose.yml -f docker-compose.prod.yml up -d --build

# Shared infra stack (Caddy ingress + Loki/Alloy/Grafana, "logging" profile).
# Grafana at http://localhost:3000; needs GRAFANA_ADMIN_PASSWORD in infra/.env.
docker network create edge   # one-time
cd infra && docker compose -p infra --profile logging up -d

# iOS + macOS (use Xcode MCP tools, NOT xcodebuild CLI)
# Build:  mcp__xcode__BuildProject (scheme: "wby" for iOS, "wbyMac" for macOS, "wbyWatch" for watchOS)
# Tests:  mcp__xcode__RunAllTests / mcp__xcode__RunSomeTests
# Issues: mcp__xcode__XcodeListNavigatorIssues
```

No linter is configured. Code should be `gofmt`-clean.

## Architecture

Three apps: a Go backend (`server/`), a SwiftUI iOS client (`ios/wby/`), and a
standalone Python GRIB2 service (`gribsvc/`, FastAPI + pygrib) that parses GRIB2
and radar GeoTIFFs into JSON values, binary float32 rasters
(`/grib/extract_raster`, what the server's grid warms use) + PNG tiles. See
`gribsvc/README.md`.

### Server Data Flow

1. **Background fetcher** (`internal/fetcher/`) polls FMI every 10 minutes, bulk-upserts stations and observations into Postgres. Each poll asks for the last 2 hours; about once an hour (and on the first poll) it asks for FMI's full 12-hour window instead, to pick up values published late.
2. **API request** hits `GET /v1/weather?lat=X&lon=Y` (`internal/api/handler.go`).
3. **Service** (`internal/weather/service.go`) orchestrates the response:
   - Finds nearest station via PostGIS spatial query (`<->` operator)
   - Returns latest observation from that station; values older than 3 h are withheld (only `observed_at` remains)
   - Values the station lacks are filled from other fresh stations within 30 km; `current.borrowed` names the source station of each such field
   - `current.feels_like` is computed from the observation; with a temperature but no wind it is the forecast feels-like of the current hour
   - Snaps coordinates to 0.01° grid (~1km) for forecast cache keys
   - Checks 3-tier cache: in-process (10min TTL) → Postgres (3h TTL) → FMI API; concurrent requests for one cell share a single upstream fetch
   - When FMI fails, persisted forecast rows of any age are served and retried after a minute; `forecast_fetched_at` in the response shows their age
   - Combines current conditions + hourly forecast (12h) + daily forecast (7-10d)
4. **FMI client** (`internal/fmi/client.go`) fetches WFS XML; **parser** (`internal/fmi/parser.go`) converts XML to domain models.
5. **Store** (`internal/store/store.go`) handles all Postgres/PostGIS persistence with `pgx/v5` batch operations.

Runtime behavior (`cmd/server/main.go`):

- **Config** (`internal/config/`) is validated at startup: any invalid env var stops the server with every problem listed. Booleans take `1`/`0`/`true`/`false`.
- **Middleware** (`internal/api/middleware.go`), outermost first: access log (one JSON line per request with `X-Request-ID`, no query string) → panic recovery → request timeout (`REQUEST_TIMEOUT_SECONDS`, default 12; a request that runs out of time gets 504) → HMAC signature.
- **Health**: `/health` is liveness only. `/health/ready` returns 503 when the database does not answer or the newest fetched observation is over 30 min old (also right after startup, until the first fetch lands); GRIB, radar, aurora, warnings and air quality freshness are reported but do not affect the status. Point uptime monitoring at `/health/ready`.
- **Background loops** run under `fetcher.Supervise` (restart after a panic, each cycle bounded by its interval) and are drained on SIGTERM. The observation fetch and GRIB download retry inside a cycle (2 s, 8 s, 30 s). An hourly loop deletes `hourly_forecasts` rows more than three days in the past.
- **FMI calls** go through `internal/fmi/http.go`, which strips the API key from errors, caps response sizes, and returns a typed `*fmi.StatusError` for non-200 answers.

### Push notifications (`PUSH_ENABLE=1`)

The iOS app registers its APNs device token with `PUT /v1/push/device`
(`internal/api/push.go`): the token, `sandbox` or `production`, and the places
it follows, each with what it wants (`warning_severity`, `warning_marine`,
`rain_start`, `rain_stop`, `aurora_level`, `summary_minute`). A registration
replaces the device's earlier one; places outside coverage or with nothing on
are dropped, and a device left with none is deleted. The body is not part of
the request signature.

`internal/push` decides what is due and `internal/apns` sends it (token auth:
`APNS_KEY` is the .p8 key in base64, with `APNS_KEY_ID`, `APNS_TEAM_ID`,
`APNS_TOPIC`). Each pass reads its targets from Postgres and records what it
sent in `push_sent`, so passes can repeat. Text is English. A token Apple
rejects (410, `BadDeviceToken`) deletes the device.

- **Warnings**: after every check of the CAP feed. One notification per device
  and warning (`root_id`), again only when the severity rises; marine warnings
  only for places that ask. Registering records the warnings then in force as
  sent.
- **Rain**: after every radar refresh, from the point nowcast: rain starting
  within 30 min at a dry place (two wet steps in a row), or stopping within
  30 min and staying dry through the rest of the nowcast. Two hours at least
  between notifications of a kind for a place.
- **Aurora**: after every R-index cycle, when the chance now reaches the
  place's level; once per place per night (noon to noon), one notification per
  device naming its places.
- **Daily summary**: checked every minute against `summary_minute` (minutes
  after midnight, Europe/Helsinki), up to 30 min late; today's daily forecast
  in a sentence or two.

### Shared infrastructure (`infra/`)

Host-wide Caddy ingress + observability live in the top-level `infra/` stack
(Compose project `infra`), separate from the Weather app so the VPS can host
multiple apps behind one ingress. Apps and Caddy meet on an external Docker
network, `edge` (created once with `docker network create edge`); databases stay
private per app.

- **Caddy** (`infra/conf/caddy/`) — the only stack that publishes ports 80/443.
  A base `Caddyfile` imports per-app fragments from `sites/`; `weather.caddy`
  routes `yourweatherapp.fi`→`weather-web:4321`, `api.…/v1/*`+`/health`+
  `/health/ready`→`weather-api:8080` (other API paths 404), `logs.…`→`grafana:3000`. Upstreams
  are the `edge` aliases set in `server/docker-compose.prod.yml`.
- **Observability** (`logging` profile) — **Alloy** (`conf/alloy/config.alloy`)
  discovers every container via the Docker socket and ships logs to **Loki**
  (`conf/loki/`, filesystem, 90-day retention), promoting the slog `level` field
  to a label. **Grafana** (`conf/grafana/provisioning/`) auto-provisions the Loki
  datasource + a host-wide "Logs Overview" dashboard (a `$project` selector
  filters by `compose_project`); served at `logs.yourweatherapp.fi` behind Caddy
  (`GRAFANA_ROOT_URL`), or `localhost:3000` directly.

Weather's own stack (`server/docker-compose.yml`) is db + gribsvc + server + web
only. The base publishes no host ports: local overlays
(`docker-compose.override.yml` / `.dev.yml`) publish them on loopback and supply
the arm64 DB image; the production overlay (`docker-compose.prod.yml`) joins
`edge` with no host ports. Explicit `-f` files disable Compose's auto-merge of
the override, so `.dev.yml` is self-contained.

### iOS Architecture

- `WeatherService` (actor): signed REST client; responses are cached only by `URLCache` per the API's `Cache-Control` headers, with no offline fallback
- `LocationService` (@Observable): CoreLocation GPS + authorization state + reverse geocoding + altitude
- `ContentView`: horizontal pager of `WeatherPageView`s (GPS page + favorites); each page loads its own weather; individual cards in `Views/Card/`
- `WeatherMapViewModel` drives the UIKit `MKMapView` bridge for the map; overlays are rendered through `TemperatureMetalRenderer`
- `APIDay`: parses and formats the API's `yyyy-MM-dd` days in the place time zone, independent of device calendar and locale
- `AuroraCard`: `/v1/aurora` chance now and per night, hidden when no darkness is coming (midnight sun); its detail charts the station's R-index
- `WarningsCard`: `/v1/warnings` for the place, first on the page and hidden when there are none; its detail lists every warning in full. The map's `warnings` layer draws `/v1/map/warnings` as `MKMultiPolygon`s, one per severity (`WarningsMapOverlay`), filtered by the scrubber's hour over five days; its legend opens the list of warnings in force at that time, and tapping an area (click on macOS) opens the ones covering that spot
- Map `airQuality` layer: `/v1/map/air-quality` rendered like the other grid layers (`air_quality_grid_fragment`, the card's five level colors, good drawn fainter), clipped to Finland, hourly 12 h back to 72 h ahead; the frame's stations are `AirQualityStationAnnotation` dots in their measured level's color, updated in place while scrubbing, with the name, level and hour in the callout
- `AirQualityCard`: `/v1/air-quality` index now with a five-step meter, after the visibility/humidity pair, hidden when the endpoint has nothing; its detail lists the pollutants and charts the hourly forecast index. On macOS it is a 2×2 tile with the next 48 hours charted
- Notifications (iOS only): `PushNotifications` (shared instance, started by the `AppDelegate` in `wbyApp.swift`) asks for permission the first time something is switched on, keeps the APNs token, and re-sends the registration whenever the per-place settings (`NotificationSettingsStore`, in `UserDefaults`), the favorites or the last GPS fix change. Settings → Notifications lists My Location and the favorites; each opens `PlaceNotificationSettingsView`, one section view per kind. The sync and the tap routing hang off `ContentView` as the `PushSync` modifier. Coordinates are sent rounded to 0.01°. A tapped notification carries `place` (`gps` or a favorite's UUID) and opens that page
- `SmartSymbol`: maps FMI SmartSymbol codes (1-77, 100+ for night) to SF Symbols
- Widgets (`wbyWidget/`, target `wbyWidgetExtension`, multiplatform: embedded in both `wby` and `wbyMac`): a Weather widget (small/medium/large home screen, circular/rectangular/inline lock screen; on macOS small/medium/large/extra large, where extra large adds the next-hour radar nowcast and refreshes on the precipitation widget's 5-min schedule) and a Next-Hour Precipitation widget (small/medium, rectangular/inline; summary + 60-min radar nowcast chart, one timeline entry per 5 min), both with the same App Intent location picker (current location or a favorite). The Weather widget's home-screen and Mac sizes flag the place's first warning (a triangle by the name; medium and larger add a line), and an entry's relevance rises while a warning is in effect. The extension compiles a hand-picked list of `wby/` files (the "Exceptions for wby folder in wbyWidgetExtension" set in the pbxproj) and has its own Inject Keys.plist phase; it defines `WIDGET_EXTENSION`, so shared views with Mac-app-only styling use `#if os(macOS) && !WIDGET_EXTENSION`. Accessory views are `#if !os(macOS)`, shared with the watch complications (see watchOS Architecture). App and widget share the App Group `group.fi.yusif.wby` on both platforms: `favorites.json` lives in its container (moved from Documents on first launch), and `SharedLocationCache` holds the last GPS fix + place name. Widget taps open `wby://location/<gps|uuid>`, handled by `ContentView.onOpenURL` on iOS and `AppModel.open(_:)` on macOS
- No third-party dependencies

### macOS Architecture

`wbyMac` (macOS 26+, `ios/wby/wbyMac/`) is a second target in the same project.
It compiles all of `wby/` except eight iOS-only files (`wbyApp`, `ContentView`,
`LocationsListView`, `WeatherMapView`, `WeatherMapUIKitBridge`,
`PushNotifications`, `NotificationSettingsView`,
`PlaceNotificationSettingsView`; see the exception set in the pbxproj); platform differences in shared files go through
`Components/Platform.swift` or `#if os(...)`.

- `AppModel` owns the shared services and the sidebar selection
- One main `Window` (`NavigationSplitView`, sidebar of locations + search, detail = `WeatherPageView` laid out as an Apple Weather–style square-tile grid by `WeatherTileLayout`: 6 columns on wide windows, 4 on medium, the stacked iOS column when narrow), plus `Settings` and a `MenuBarExtra`. Nothing opens a new window. Card details are Apple Weather–style popovers anchored to the card (`detailPresentation` / `detailPopover` in `Components/DetailPresentation.swift`: a sheet on iOS, a popover with an icon + title header, no Done button and no scroll indicators on macOS). Weather Map and Leaderboard are sheets with an in-content glass close button (Esc) instead of a toolbar: Weather Map (`WeatherMapAppKitBridge`; right-click or press-and-hold drops a pin; `MacWeatherMapSheet` builds the map view model when the sheet opens and shuts it down when it closes; ⇧⌘M), Leaderboard (⇧⌘L)
- ⌘R refreshes through the `weatherRefreshRequest` environment value; ⌘1–9 and ⌘[ / ⌘] switch locations
- Embeds the shared widget extension (see Widgets above). Signing comes from `wbyMac.entitlements` (App Group only; sandbox, network and location come from `ENABLE_*` build settings) and `wbyMac-Info.plist` (the `wby` URL scheme), both at `ios/wby/`

### watchOS Architecture

`wbyWatch` (watchOS 26+, `ios/wby/wbyWatch/`, bundle `fi.yusif.wby.watchkitapp`)
is embedded in the iOS app (`Embed Watch Content`) but makes its own signed
requests, so it works without the phone. Like the widget it compiles a
hand-picked list of `wby/` files (the "Exceptions for wby folder in wbyWatch"
set in the pbxproj) plus `WeatherEntry`, `RainEntry`, `NowcastSummary` and
`NowcastChart` from `wbyWidget/`; it has its own Inject Keys.plist phase. It
does not compile `Models/Precipitation.swift`, whose `PrecipitationKind`
clashes with the widget's.

- The `wbyWatch` scheme builds the watch app and the iOS companion, like Xcode's own watch schemes. Canvas previews of watch files need that scheme selected; under `wby` or `wbyMac` they fail
- `WatchRootView`: horizontal page `TabView` of the GPS page + favorites; `onOpenURL` opens `wby://location/<gps|uuid>` from a complication tap
- `WatchWeatherPage`: a `NavigationStack` per location (the place name is the inline title under the clock) around one scroll view: now header, warnings (hidden when there are none), next-hour rain (hidden without radar coverage), the upcoming hours of the 12 embedded in `/v1/weather`, daily rows (`DailyForecastCard` with watch metrics), air quality, aurora (hidden without darkness). Weather comes through `WeatherStore`; each view builds a `WeatherEntry`, the same type the widgets render
- Favorites are read-only on the watch. The iPhone app pushes them with WatchConnectivity (`WatchFavoritesSync`, `updateApplicationContext`); `WatchFavoritesReceiver` writes them into the watch's own `group.fi.yusif.wby` container through `FavoritesStore.replaceAll`, where the complications read them
- Complications: `wbyWatchWidgetExtension` (bundle `fi.yusif.wby.watchkitapp.widget`) has no folder of its own. It compiles `wbyWidget/` minus the home-screen layouts (see its exception set) and shares `wbyWidget/Info.plist`. Weather: circular, rectangular, inline, corner; Next-Hour Precipitation: rectangular, inline, corner. `recommendations()` returns `[]` so the face editor shows the location picker. Accessory views are `#if !os(macOS)`, corner views `#if os(watchOS)`

## Key Conventions

- **Commit style**: scoped imperative subjects — `server: ...`, `ios: ...`, `feat: ...`, `fix: ...`
- **JSON contract**: backend uses snake_case; Swift maps via `CodingKeys`
- **Error wrapping**: `fmt.Errorf("context: %w", err)`
- **Logging**: `log/slog` with JSON output
- **Nullable numerics**: FMI returns NaN for missing values; Go models use `*float64`, Swift uses optionals
- **One view per file** in `ios/wby/wby/Views/`

## Database

Migrations in `server/migrations/` (numbered SQL files, applied sequentially by `local-dev.sh`). Key tables:

- `stations` — FMISID primary key, PostGIS `geography` column with GIST index; `sea` marks lighthouses, skerries, outer islands and exposed capes (hand-set in migration 022), which the leaderboard leaves out
- `observations` — foreign key to stations, timestamped weather parameters + `extra` JSONB
- `forecasts` — keyed by grid lat/lon + date, 20+ forecast parameter columns
- `hourly_forecasts` — keyed by grid lat/lon + forecast time
- `aurora_rindex` — FMI R-index per magnetometer station and 5-min mark, kept a week
- `warnings`, `warning_areas` — FMI's warnings in force or coming and their areas (PostGIS multipolygons); replaced as a whole on every feed change
- `air_quality_stations`, `air_quality_observations` — FMI's and the municipalities' air quality stations and their hourly index and concentrations, kept two days
- `push_devices`, `push_places`, `push_sent` — APNs device tokens, the places each follows with its notification settings, and what was sent to it (see Push notifications)
- `climate_normals` — FMI's published monthly 1991–2020 normals (`cmd/import-normals`), served by `/v1/climate-normals`
- `daily_climate_normals` — per calendar day (month+day, incl. 29 Feb): temperature avg/high/low, feels-like avg/high/low (wind chill from hourly temp+wind), wind avg, daily max gust, humidity, precipitation mm, wet-day share (≥0.1 mm), snow depth, plus 24-hour UTC curves for temp/feels-like/wind/humidity. Computed from station history by `cmd/import-daily-normals` (`-from-climate-normals` covers every station with official monthly normals, ~102 of 106; stations with hourly params get the curves, from ~2000 at best, hourly precip only from 2012 so precip stays daily). Hourly-derived normals need ≥10 years of record; daily fields need half the period. Where FMI's hourly product covers a station only briefly (e.g. Pirkkala from 2019) the importer falls back to the raw 10-minute query at a one-hour step (temperature, humidity, wind; no gusts), after a one-week probe for wind. Raw FMI observations are cached as one CSV per calendar year under `data/fmi-observations/<fmisid>/{daily,hourly,hourly-instant}/<year>.csv` (gitignored; a year file is written after every fetch, empty when FMI returned nothing or the wind probe failed, so its presence alone means "fetched"), so reruns and overlapping periods fetch only the years missing on disk. Older per-period files (`daily-1991-2020.csv` etc.) are split into year files the first time a station is imported. Each row also carries the station's record length in year-equivalents (`daily_years`, `hourly_years`); `/v1/climate-normals/daily` picks the station within 50 km by distance plus 3 km per missing year of daily record, and when that station has no hourly curves for the day borrows them from the best hourly-covered station, rebased to the primary's daily mean (`hourly_station` in the response). Rows imported before migration 011 rank as zero coverage, i.e. by distance only, until re-imported. The endpoint also returns a `precipitation` block: observed mm so far today and month-to-date (hourly `PRA_PT1H_ACC` from FMI since the 1st, cached per station-hour) against the daily normals summed over the same days. The app prefers the daily card and falls back to the monthly one only where no daily normals exist.

## FMI Data Sources

### WFS (opendata.fmi.fi)

Stored queries used via the public WFS endpoint:

| Query | Purpose |
|-------|---------|
| `fmi::observations::weather::timevaluepair` | All Finnish station observations (bbox 19,59,32,71) |
| `fmi::observations::radiation::timevaluepair` | Radiation data (merged by station/time) |
| `fmi::forecast::edited::weather::scandinavia::point::timevaluepair` | Point forecasts (Harmonie model, 11-day window). Requests an explicit `parameters` list (`forecastParameters` in `client.go`): FMI's defaults plus `SmartSymbol` |
| `fmi::forecast::harmonie::surface::point::timevaluepair` | Hourly `Visibility` only (the edited forecast has none), merged into `hourly_forecasts`. Covers the latest run out to ~66 h; 75 km means unlimited. `/v1/weather/hourly` adds `observed_visibility`: today's hourly values from the nearest station within 30 km that measures it |

| `urban::observations::airquality::hourly::timevaluepair`, `fmi::observations::airquality::hourly::timevaluepair` | Hourly air quality index and concentrations of every station (see Air quality) |
| `fmi::forecast::silam::airquality::surface::point::timevaluepair` | SILAM hourly concentrations for a point, about 4.5 days ahead (see Air quality) |
| `fmi::forecast::silam::airquality::surface::grid` | Lists the SILAM runs on offer; each is then downloaded as NetCDF from the download service (see Air quality) |

Daily forecasts are bucketed by the place's **local calendar day** (Europe/Helsinki;
the app covers Finland only), fetched from local midnight so today's aggregates
include the elapsed hours. `DailyForecast.Date` carries the calendar date only
(UTC midnight) and consumers that need instants convert it with the place
timezone. Hourly forecasts are fetched and stored from local midnight through
FMI's ten-day window; `/v1/weather` embeds the next 12 hours and
`/v1/weather/hourly` returns the full window.

The `symbol` field on hourly/daily forecasts is FMI's **SmartSymbol** code (1–77;
`+100` = night variant, assigned by FMI), the same scheme the official FMI app
uses. The daily symbol is Apple-Weather-style: the most severe SmartSymbol of
the daytime hours (07:00–18:59 local; thunder > hail > snow > sleet > freezing
> rain > drizzle > fog > cloud > clear, ties to the hour nearest 15:00), always
the day variant, so a rainy morning before a clear afternoon shows rain.
`weather_symbol3_mode` carries the older `WeatherSymbol3` code for reference only.

Radiation observations come from a separate query and are merged into the nearest station's data as a fallback when the primary station lacks a radiometer.

### Open radar composites (openwms.fmi.fi / S3)

Keyless 5-min radar composites (`RADAR_FETCH_ENABLE=1`) come from one of two
sources, `RADAR_SOURCE`:

- `wms` (default): the open WMS rain-rate layer `Radar:radar_finland_cappi_rate`
  (FMI retired `suomi_rr_eureffin` at the end of Nov 2026). Its built-in styles
  return rescaled display bytes, not values, so the fetcher POSTs GetMap with an
  `SLD_BODY` that puts each log-spaced mm/h interval on its own gray level
  (`internal/fmi/radar.go`; 255 ColorMap entries at most, or GeoServer switches
  to a 16-bit palette). Native -1 means outside coverage.
- `s3`: the national dBZ composite from the public `fmi-opendata-radar-geotiff`
  bucket (`finrad/…_finland_cappi_600_dbzh_finrad_qc.tif`, 250 m EPSG:3067),
  converted with Z = `RADAR_ZR_A`·R^`RADAR_ZR_B` (default 200/1.6).

The fetcher downloads each raw file into the gribsvc volume and POSTs gribsvc
`/radar/ingest` (`gribsvc/app/radar.py`), which decodes it onto the EPSG:4326
frame grid and writes the frame (uint16, value÷100 = mm/h, 65535 = outside
coverage) plus a JSON sidecar. The fetcher keeps a rolling ~70min window.
`RADAR_COMPARE_SOURCE` fetches the other source into `radar_cmp_rr_*` frames
that nothing serves; `docker exec wby-gribsvc-1 python -m app.compare_radar >
report.html` compares the pairs. After new frames land the server POSTs gribsvc
`/nowcast/run`, which extrapolates the newest frames (OpenCV DIS optical flow
+ backward semi-Lagrangian advection, `gribsvc/app/nowcast.py`) into
`nowcast_rr_*` frames out to +75min in the same encoding.
`/v1/map/precipitation/observed` serves past scrubber frames and
`/v1/map/precipitation/nowcast` future ones; clients render both client-side
like the 12h forecast. `/v1/precipitation/nowcast?lat&lon` samples the same
cached frames at one place (3×3-cell mean, mm/h): the newest observed frame,
then 5-min nowcast steps out to +60 min, for the next-hour precipitation widget.

### Aurora (`AURORA_FETCH_ENABLE=1`)

`/v1/aurora?lat&lon` combines three keyless sources, each rated on Yr's scale
(none/low/medium/high/very_high) as `activity`, and as `chance` after the sky:
the sun 6° below the horizon at least (one step off above −12°), middle-and-low
cloud under 60% (one step off up to 90%, none beyond).

- **Now**: FMI's R-index, computed by the server (`internal/aurora/rindex.go`)
  from the open WFS `fmi::observations::magnetometer::simple` 10-s data, every
  5 min, into `aurora_rindex` (6 h catch-up after a gap). Formula, thresholds and
  per-station quiet constants match FMI's R-index service
  (`space.fmi.fi/image/realtime/SSA/r-index/`) to about ±1 at 10 stations
  (Sodankylä, Muonio and Nurmijärvi are not in open data); FMI despikes some
  bursts the open data keeps. A place interpolates the stations just south and
  north of it in dipole geomagnetic latitude.
- **Next hour**: NOAA SWPC OVATION (`/json/ovation_aurora_latest.json`, every
  10 min, held in memory), under 5% counts as none. `/v1/map/aurora` serves it
  over Finland as a 0.1° grid in the precipitation-grid shape, each cell faded
  by darkness (none above −6° sun, all from −12°); clients render it as the
  single-frame `aurora` map layer.
- **Nights**: NOAA's 3-day Kp forecast (hourly, in memory) against Yr's Kp
  threshold for the place's geomagnetic latitude; each night runs noon to noon
  local and is rated by its best dark hour.

### Warnings (`WARNINGS_FETCH_ENABLE=1`)

FMI's keyless CAP feed (`FMI_ALERTS_URL`, default
`https://alerts.fmi.fi/cap/feed/atom_en-GB.xml`; profile at
`alerts.fmi.fi/cap/profile/current/`) lists every warning for the next 0–5 days
in Finnish, Swedish and English. It is a full snapshot: each update reissues
every warning under a new identifier, with `references` naming the issues it
supersedes. The fetcher polls it every 5 min with `If-None-Match`
(`internal/fmi/cap.go`, `internal/fetcher/warnings.go`) and swaps the stored set
in one transaction; `root_id` carries a warning's first identifier across
reissues and is the `id` the API returns. Tests, cancellations and green alerts
are left out. Flood warnings are SYKE's and not in the feed.

- `/v1/warnings?lat&lon[&lang=en|fi|sv]`: warnings whose area contains the
  place, plus marine ones (`sea*` event codes) for sea areas within 10 km,
  land first and the most severe of each first. `event` and `causes` are FMI's
  codes in snake_case; `severity` is yellow/orange/red.
- `/v1/map/warnings[&lang]`: every unexpired warning with its areas' polygons
  (rings of flat lat, lon pairs).

### Air quality (`AIR_QUALITY_FETCH_ENABLE=1`)

`/v1/air-quality?lat&lon` serves FMI's hourly air quality index, 1 good to 5
very poor (`internal/airquality`): each pollutant's concentration (µg/m³) is
rated against FMI's bounds and the highest rating is the index. Both sources
are keyless WFS.

- **Stations**: about 90 municipal and FMI background stations, almost all
  south of Oulu, fetched every 15 min (`internal/fetcher/airquality.go`; the
  last 6 h, 24 h on the first poll) into `air_quality_observations`. FMI
  publishes the index itself (`AQINDEX_PT1H_avg`) and it is served as
  published; most stations measure only some of PM2.5, PM10, NO2, O3 and SO2.
  A place gets the nearest station within 10 km whose index is under 3 h old
  (`current.source` = `station`).
- **SILAM model**: hourly concentrations for any point, one run a day, fetched
  on request per 0.1° cell and held in memory for an hour. It has no index of
  its own, so the server computes one. It is the `hourly` forecast and `days`
  (worst hour per local day) everywhere, and `current` (`source` = `model`)
  where no station is near. The model does not see street-level sources.

`dominant` names the pollutant behind an index. With neither a station nor a
forecast the endpoint answers 503.

`/v1/map/air-quality[?time]` draws the model as a map layer. Every hour the
server looks for a new SILAM run (`internal/fetcher/airquality_grid.go`) and
downloads it over Finland at 0.1° from the keyless download service
(`producer=silamaq_europe_surface`, `format=netcdf`, one pollutant per request,
about 8 MB each), read by a small classic-NetCDF reader (`internal/fmi/netcdf.go`).
The run is held in memory as an index per cell and hour, from 12 hours back
(taken from the previous run, which starts at origin +1 h) to the run's end.
Cells carry the index on a continuous scale: the whole part is the level and
the fraction how far the worst pollutant has come toward the next level
(`Concentrations.IndexValue`), rounded down to 0.1 so the wire format never
lifts a cell into the next level. Past and current hours add each station's
measured index at that hour (the current hour: its newest within 3 h); future
hours have none. An hour outside the run is 404.

### Timeseries (data.fmi.fi)

UV forecast data is fetched from the Smartmet Timeseries API at `data.fmi.fi` using `producer=uv`. Requires `FMI_API_KEY` env var. When no API key is configured, UV data is gracefully skipped.
