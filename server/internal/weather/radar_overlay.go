package weather

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"time"
)

// RadarObsSpan is how far back the radar observation grid is offered — matches
// the scrubber's past window plus a little slack for frame latency.
const RadarObsSpan = time.Hour

// RadarNowcastSpan is how far forward the extrapolation nowcast grid is
// offered — the scrubber's future window.
const RadarNowcastSpan = time.Hour

// radarFrameStep is the composite publish cadence.
const radarFrameStep = 5 * time.Minute

// RadarFrameFile is the deterministic on-disk name for the composite frame
// valid at the given instant. The fetcher writes frames under this name and
// this service addresses them by it, so neither needs a listing round-trip.
func RadarFrameFile(at time.Time) string {
	return "radar_rr_" + at.UTC().Format("20060102T1504Z") + ".tif"
}

// RadarCompareFrameFile is the on-disk name of the frame from the secondary
// (comparison) radar source. Nothing serves these; they exist to be compared
// with RadarFrameFile frames.
func RadarCompareFrameFile(at time.Time) string {
	return "radar_cmp_rr_" + at.UTC().Format("20060102T1504Z") + ".tif"
}

// RadarIngest asks gribsvc to decode a raw radar download (Src, a file in the
// shared data dir) into the frame Out on the BBox/Width/Height lat/lon grid.
// Encoding is the source-specific decoding recipe, passed through as JSON.
type RadarIngest struct {
	Src      string    `json:"src"`
	Out      string    `json:"out"`
	Time     string    `json:"time"`
	BBox     []float64 `json:"bbox"`
	Width    int       `json:"width"`
	Height   int       `json:"height"`
	Encoding any       `json:"encoding"`
	Source   string    `json:"source,omitempty"`
}

// NowcastFrameFile is the on-disk name of the extrapolation nowcast frame valid
// at the given instant, written by gribsvc's nowcast run.
func NowcastFrameFile(at time.Time) string {
	return "nowcast_rr_" + at.UTC().Format("20060102T1504Z") + ".tif"
}

// RadarPrecipitationSource fetches a rain-rate raster (mm/h, as a FieldGrid)
// from one per-timestamp radar frame file in gribsvc. Soft misses (frame file
// not on disk yet) return a nil grid and nil error. Optional.
type RadarPrecipitationSource interface {
	GridForFile(ctx context.Context, file string, minLon, minLat, maxLon, maxLat float64, at time.Time) (*FieldGrid, time.Time, error)
}

// SetRadarPrecipitationSource configures the keyless radar-composite source for
// the precipitation observation grid. A nil source (the default) disables the
// observation and nowcast grids.
func (s *Service) SetRadarPrecipitationSource(src RadarPrecipitationSource) {
	s.radarPrecip = src
}

// GetPrecipitationObservationGrid returns the radar rain-rate raster (mm/h)
// nearest at-or-before the requested instant, over the full radar extent (the
// request bbox selects nothing; clients position the raster by the extent in
// the response, like the forecast grid). Time snaps to the 5-min frame cadence;
// a zero time means the newest available frame. Frames are served from the
// per-frame cache populated by WarmRadarGrids after each radar fetch; a request
// never reads gribsvc itself. Returns ErrPrecipitationDisabled when the source
// is unconfigured or no cached frame within tolerance exists, so the handler
// can answer 404.
func (s *Service) GetPrecipitationObservationGrid(ctx context.Context, req PrecipitationOverlayRequest) (*PrecipitationForecastGrid, error) {
	if s.radarPrecip == nil {
		return nil, ErrPrecipitationDisabled
	}

	now := time.Now().UTC()
	target := req.Time.UTC().Truncate(radarFrameStep)
	if req.Time.IsZero() {
		target = now.Truncate(radarFrameStep)
	}
	// Reject targets outside the served window (future frames belong to the
	// forecast sources; older ones have been pruned).
	if target.After(now.Add(radarFrameStep)) || target.Before(now.Add(-RadarObsSpan-2*radarFrameStep)) {
		return nil, ErrPrecipitationDisabled
	}

	// Walk back a few frames from the target: the newest slot lags publication
	// by a couple of minutes, and individual frames can be missing.
	for i := 0; i < 3; i++ {
		at := target.Add(time.Duration(-i) * radarFrameStep)
		if cached, ok := s.radarPrecipCache.Get(radarGridKey(at)); ok {
			return cached, nil
		}
	}
	return nil, ErrPrecipitationDisabled
}

// fetchRadarGrid loads one radar frame from gribsvc and caches it. A nil
// result with a nil error is a soft miss (frame not on disk).
func (s *Service) fetchRadarGrid(ctx context.Context, at time.Time) (*PrecipitationForecastGrid, error) {
	grid, validTime, err := s.radarPrecip.GridForFile(ctx, RadarFrameFile(at),
		precipGridMinLon, precipGridMinLat, precipGridMaxLon, precipGridMaxLat, time.Time{})
	if err != nil {
		return nil, fmt.Errorf("fetch radar grid: %w", err)
	}
	if grid == nil || len(grid.Values) == 0 {
		return nil, nil
	}
	if validTime.IsZero() {
		validTime = at
	}

	minV, maxV := grid.GridRange()
	out := &PrecipitationForecastGrid{
		DataTime: validTime.UTC().Truncate(time.Second),
		Min:      minV,
		Max:      maxV,
		Grid:     grid,
	}
	s.radarPrecipCache.Set(radarGridKey(at), out)
	return out, nil
}

// Radar and nowcast frames share radarPrecipCache, so each key family carries
// its own prefix and is pruned independently.
const (
	radarGridPrefix   = "radarprecipgrid:"
	nowcastGridPrefix = "nowcastprecipgrid:"
)

// radarPruneSlackFrames keeps a few frames older than the warmed window so the
// walk-back in GetPrecipitationObservationGrid still finds the oldest targets
// it accepts.
const radarPruneSlackFrames = 4

func radarGridKey(at time.Time) string {
	return radarGridPrefix + at.Format(time.RFC3339)
}

func nowcastGridKey(at time.Time) string {
	return nowcastGridPrefix + at.Format(time.RFC3339)
}

// frameWindow lists the frame instants from base+from steps through base+to
// steps, inclusive.
func frameWindow(base time.Time, from, to int) []time.Time {
	out := make([]time.Time, 0, to-from+1)
	for i := from; i <= to; i++ {
		out = append(out, base.Add(time.Duration(i)*radarFrameStep))
	}
	return out
}

// GetPrecipitationNowcastGrid returns the extrapolation-nowcast rain-rate
// raster (mm/h) for the requested future instant, snapped to the 5-min frame
// cadence; a zero time means the next frame. Frames are served from the cache
// WarmNowcastGrids refreshes after every nowcast run. Returns
// ErrPrecipitationDisabled when the source is unconfigured, the target is
// outside the served window, or the frame isn't cached, so the handler can
// answer 404.
func (s *Service) GetPrecipitationNowcastGrid(ctx context.Context, req PrecipitationOverlayRequest) (*PrecipitationForecastGrid, error) {
	if s.radarPrecip == nil {
		return nil, ErrPrecipitationDisabled
	}

	now := time.Now().UTC()
	target := req.Time.UTC().Truncate(radarFrameStep)
	if req.Time.IsZero() {
		target = now.Truncate(radarFrameStep).Add(radarFrameStep)
	}
	if target.Before(now.Add(-radarFrameStep)) || target.After(now.Add(RadarNowcastSpan+2*radarFrameStep)) {
		return nil, ErrPrecipitationDisabled
	}

	if cached, ok := s.radarPrecipCache.Get(nowcastGridKey(target)); ok {
		return cached, nil
	}
	return nil, ErrPrecipitationDisabled
}

// fetchNowcastGrid loads one nowcast frame from gribsvc and (re)sets its cache
// entry, bypassing any cached value — the warm pass uses this to replace stale
// predictions after each run.
func (s *Service) fetchNowcastGrid(ctx context.Context, at time.Time) (*PrecipitationForecastGrid, error) {
	grid, validTime, err := s.radarPrecip.GridForFile(ctx, NowcastFrameFile(at),
		precipGridMinLon, precipGridMinLat, precipGridMaxLon, precipGridMaxLat, time.Time{})
	if err != nil {
		return nil, fmt.Errorf("fetch nowcast grid: %w", err)
	}
	if grid == nil || len(grid.Values) == 0 {
		return nil, ErrPrecipitationDisabled
	}
	if validTime.IsZero() {
		validTime = at
	}

	minV, maxV := grid.GridRange()
	out := &PrecipitationForecastGrid{
		DataTime: validTime.UTC().Truncate(time.Second),
		Min:      minV,
		Max:      maxV,
		Grid:     grid,
	}
	s.radarPrecipCache.Set(nowcastGridKey(at), out)
	return out, nil
}

// NowcastRunner triggers a gribsvc nowcast recompute.
type NowcastRunner interface {
	RunNowcast(ctx context.Context) error
}

// nowcastMaxOutage is how long nowcast runs may keep failing before the
// predictions of the last successful run stop being served.
const nowcastMaxOutage = 15 * time.Minute

// RunNowcast triggers a nowcast recompute through the radar source and tracks
// since when runs have been failing.
func (s *Service) RunNowcast(ctx context.Context) error {
	runner, ok := s.radarPrecip.(NowcastRunner)
	if !ok {
		return nil
	}
	if err := runner.RunNowcast(ctx); err != nil {
		s.nowcastFailingSince.CompareAndSwap(0, time.Now().UnixNano())
		return err
	}
	s.nowcastFailingSince.Store(0)
	return nil
}

// WarmNowcastGrids re-fetches every nowcast frame in the served window,
// overwriting cache entries left from the previous run. Intended to run after
// each nowcast run; best-effort like WarmRadarGrids. Once runs have been
// failing for nowcastMaxOutage it drops the cached frames instead.
func (s *Service) WarmNowcastGrids(ctx context.Context) {
	if s.radarPrecip == nil {
		return
	}
	if since := s.nowcastFailingSince.Load(); since != 0 && time.Since(time.Unix(0, since)) > nowcastMaxOutage {
		s.radarPrecipCache.DeleteIf(func(k string) bool { return strings.HasPrefix(k, nowcastGridPrefix) })
		slog.Error("nowcast runs keep failing, dropped nowcast grids", "failing_since", time.Unix(0, since).UTC())
		return
	}

	start := time.Now()
	base := start.UTC().Truncate(radarFrameStep)
	frames := int(RadarNowcastSpan / radarFrameStep)
	warmed := 0
	for i := 1; i <= frames+1; i++ {
		if ctx.Err() != nil {
			return
		}
		if _, err := s.fetchNowcastGrid(ctx, base.Add(time.Duration(i)*radarFrameStep)); err == nil {
			warmed++
		}
	}
	pruneWarmCachePrefix(s.radarPrecipCache, nowcastGridPrefix, nowcastGridKey,
		frameWindow(base, -1, frames+1))
	slog.Info("warmed nowcast precipitation grids",
		"frames", warmed,
		"span", RadarNowcastSpan,
		"duration", time.Since(start),
	)
}

// WarmRadarGrids pre-populates the radar observation grid cache for every
// frame in the served window. Runs at startup and after each radar fetch
// cycle; it is the only path that reads radar frames from gribsvc. Frames
// already cached are skipped.
func (s *Service) WarmRadarGrids(ctx context.Context) {
	if s.radarPrecip == nil {
		return
	}

	start := time.Now()
	base := start.UTC().Truncate(radarFrameStep)
	frames := int(RadarObsSpan / radarFrameStep)
	warmed := 0
	var newest time.Time
	for i := 0; i <= frames; i++ {
		if ctx.Err() != nil {
			return
		}
		at := base.Add(time.Duration(-i) * radarFrameStep)
		_, held := s.radarPrecipCache.Get(radarGridKey(at))
		if !held {
			grid, err := s.fetchRadarGrid(ctx, at)
			held = err == nil && grid != nil
		}
		if held {
			warmed++
			if newest.IsZero() {
				newest = at
			}
		}
	}
	if newest.IsZero() {
		s.newestRadarGridAt.Store(0)
	} else {
		s.newestRadarGridAt.Store(newest.UnixNano())
	}
	pruneWarmCachePrefix(s.radarPrecipCache, radarGridPrefix, radarGridKey,
		frameWindow(base, -(frames+radarPruneSlackFrames), 0))
	slog.Info("warmed radar precipitation grids",
		"frames", warmed,
		"span", RadarObsSpan,
		"duration", time.Since(start),
	)
}
