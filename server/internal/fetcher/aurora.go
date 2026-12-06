package fetcher

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"wby/internal/aurora"
	"wby/internal/fmi"
)

type MagnetometerSource interface {
	FetchMagnetometer(ctx context.Context, start, end time.Time) ([]fmi.MagnetometerValue, error)
}

type RIndexStore interface {
	LatestRIndexTime(ctx context.Context) (time.Time, error)
	UpsertRIndex(ctx context.Context, values []aurora.RValue) error
	PruneRIndex(ctx context.Context) (int64, error)
}

type SpaceWeatherSource interface {
	FetchOvation(ctx context.Context) (aurora.Ovation, error)
	FetchKpForecast(ctx context.Context) ([]aurora.KpPeriod, error)
}

// The R-index catch-up after a gap reaches back at most rIndexCatchUp,
// fetched in rIndexChunk requests; each cycle recomputes the last
// rIndexOverlap marks for samples FMI published late.
const (
	rIndexCatchUp = 6 * time.Hour
	rIndexChunk   = 2 * time.Hour
	rIndexOverlap = 2
	// rIndexDelay is how long after a mark the cycle runs, so FMI has the
	// mark's samples.
	rIndexDelay = 100 * time.Second

	OvationInterval = 10 * time.Minute
	KpInterval      = time.Hour
)

type AuroraFetcher struct {
	mag   MagnetometerSource
	store RIndexStore
	swpc  SpaceWeatherSource
	feed  *aurora.Feed

	onRIndex func(context.Context)

	mu           sync.Mutex
	newestRIndex time.Time
}

func NewAuroraFetcher(mag MagnetometerSource, store RIndexStore, swpc SpaceWeatherSource, feed *aurora.Feed) *AuroraFetcher {
	return &AuroraFetcher{mag: mag, store: store, swpc: swpc, feed: feed}
}

// OnRIndex sets a function to run after every cycle that stored new R-index
// values.
func (a *AuroraFetcher) OnRIndex(fn func(context.Context)) {
	a.onRIndex = fn
}

// NewestRIndexAt is the newest R-index time stored since the process started.
func (a *AuroraFetcher) NewestRIndexAt() time.Time {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.newestRIndex
}

// RunRIndexLoop computes the R-index of every station once immediately and
// then shortly after each five-minute mark.
func (a *AuroraFetcher) RunRIndexLoop(ctx context.Context) {
	slog.Info("r-index fetcher starting")
	for {
		cycle(ctx, aurora.RIndexStep, a.updateRIndex)
		next := time.Now().Truncate(aurora.RIndexStep).Add(aurora.RIndexStep + rIndexDelay)
		if time.Until(next) > aurora.RIndexStep {
			next = next.Add(-aurora.RIndexStep)
		}
		select {
		case <-ctx.Done():
			slog.Info("r-index fetcher stopped")
			return
		case <-time.After(time.Until(next)):
		}
	}
}

func (a *AuroraFetcher) updateRIndex(ctx context.Context) {
	start := time.Now()
	latest, err := a.store.LatestRIndexTime(ctx)
	if err != nil {
		slog.Error("failed to read the latest r-index", "err", err)
		return
	}
	first := rIndexFirstMark(latest, start)
	values, err := a.computeRIndex(ctx, first, start)
	if errors.Is(err, context.Canceled) {
		return
	}
	if err != nil {
		slog.Error("failed to fetch magnetometer data from FMI", "err", err)
	}
	if len(values) == 0 {
		if err == nil {
			slog.Warn("magnetometer data gave no r-index values", "from", first)
		}
		return
	}
	if err := a.store.UpsertRIndex(ctx, values); err != nil {
		slog.Error("failed to store r-index", "err", err)
		return
	}
	var newest time.Time
	for _, v := range values {
		if v.Time.After(newest) {
			newest = v.Time
		}
	}
	a.mu.Lock()
	if newest.After(a.newestRIndex) {
		a.newestRIndex = newest
	}
	a.mu.Unlock()
	if _, err := a.store.PruneRIndex(ctx); err != nil {
		slog.Warn("failed to prune r-index", "err", err)
	}
	slog.Info("r-index updated", "values", len(values), "from", first, "newest", newest, "duration", time.Since(start))
	if a.onRIndex != nil {
		a.onRIndex(ctx)
	}
}

// rIndexFirstMark is the first five-minute mark the next cycle computes.
func rIndexFirstMark(latest, now time.Time) time.Time {
	floor := now.Add(-rIndexCatchUp).Truncate(aurora.RIndexStep)
	first := latest.Truncate(aurora.RIndexStep).Add(-rIndexOverlap * aurora.RIndexStep)
	if latest.IsZero() || first.Before(floor) {
		return floor
	}
	return first
}

// computeRIndex fetches the samples for the marks from first up to now and
// returns the R-index of each station at each mark its samples cover. Chunks
// fetched before a failure still count.
func (a *AuroraFetcher) computeRIndex(ctx context.Context, first, now time.Time) ([]aurora.RValue, error) {
	samples := map[string]map[time.Time]aurora.Vector{}
	newest := map[string]time.Time{}
	var fetchErr error
	for from := first.Add(-aurora.RIndexWindow); from.Before(now); from = from.Add(rIndexChunk) {
		to := from.Add(rIndexChunk)
		if to.After(now) {
			to = now
		}
		values, err := a.mag.FetchMagnetometer(ctx, from, to)
		if err != nil {
			fetchErr = err
			break
		}
		for _, v := range values {
			st, ok := aurora.StationAt(v.Lat, v.Lon)
			if !ok {
				continue
			}
			byTime := samples[st.Code]
			if byTime == nil {
				byTime = map[time.Time]aurora.Vector{}
				samples[st.Code] = byTime
			}
			t := v.Time.UTC()
			vec, ok := byTime[t]
			if !ok {
				vec = aurora.Missing
			}
			switch v.Component {
			case 'X':
				vec.X = v.Value
			case 'Y':
				vec.Y = v.Value
			case 'Z':
				vec.Z = v.Value
			}
			byTime[t] = vec
			if t.After(newest[st.Code]) {
				newest[st.Code] = t
			}
		}
	}

	var out []aurora.RValue
	for _, st := range aurora.Stations {
		byTime := samples[st.Code]
		if byTime == nil {
			continue
		}
		for mark := first; !mark.After(now); mark = mark.Add(aurora.RIndexStep) {
			if mark.Add(-10 * time.Second).After(newest[st.Code]) {
				break
			}
			if r, ok := aurora.RIndex(byTime, mark, st.Quiet); ok {
				out = append(out, aurora.RValue{Station: st.Code, Time: mark, R: r})
			}
		}
	}
	return out, fetchErr
}

// RunOvationLoop keeps the feed's OVATION grid fresh.
func (a *AuroraFetcher) RunOvationLoop(ctx context.Context) {
	runEvery(ctx, OvationInterval, func(ctx context.Context) {
		g, err := a.swpc.FetchOvation(ctx)
		if errors.Is(err, context.Canceled) {
			return
		}
		if err != nil {
			slog.Error("failed to fetch OVATION from SWPC", "err", err)
			return
		}
		a.feed.SetOvation(g)
		slog.Info("ovation fetched", "observed_at", g.ObservedAt, "forecast_at", g.ForecastAt)
	})
}

// RunKpLoop keeps the feed's Kp forecast fresh.
func (a *AuroraFetcher) RunKpLoop(ctx context.Context) {
	runEvery(ctx, KpInterval, func(ctx context.Context) {
		periods, err := a.swpc.FetchKpForecast(ctx)
		if errors.Is(err, context.Canceled) {
			return
		}
		if err != nil {
			slog.Error("failed to fetch the Kp forecast from SWPC", "err", err)
			return
		}
		a.feed.SetKp(periods)
		slog.Info("kp forecast fetched", "periods", len(periods), "last", periods[len(periods)-1].Start)
	})
}

// runEvery runs fn once immediately and then on each tick until ctx is
// cancelled, each run bounded by the interval.
func runEvery(ctx context.Context, interval time.Duration, fn func(context.Context)) {
	cycle(ctx, interval, fn)
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			cycle(ctx, interval, fn)
		}
	}
}
