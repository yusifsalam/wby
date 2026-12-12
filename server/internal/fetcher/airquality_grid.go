package fetcher

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"wby/internal/airquality"
)

const (
	// AirQualityGridInterval is how often FMI is asked for a new SILAM run;
	// there is one a day.
	AirQualityGridInterval = time.Hour
	// AirQualityGridPast is how many hours before the current one the grid
	// keeps, for the map's scrubber.
	AirQualityGridPast = 12 * time.Hour
)

type AirQualityGridSource interface {
	FetchAirQualityRuns(ctx context.Context) ([]airquality.RunInfo, error)
	FetchAirQualityRun(ctx context.Context, run airquality.RunInfo, start, end time.Time) (*airquality.ModelRun, error)
}

// AirQualityGridFetcher keeps the newest SILAM run in the feed as an index
// grid, with the hours before its start taken from the run before it.
type AirQualityGridFetcher struct {
	source AirQualityGridSource
	feed   *airquality.GridFeed
	now    func() time.Time
}

func NewAirQualityGridFetcher(source AirQualityGridSource, feed *airquality.GridFeed) *AirQualityGridFetcher {
	return &AirQualityGridFetcher{source: source, feed: feed, now: time.Now}
}

func (a *AirQualityGridFetcher) RunLoop(ctx context.Context) {
	slog.Info("air quality grid fetcher starting", "interval", AirQualityGridInterval.String())
	runEvery(ctx, AirQualityGridInterval, a.update)
	slog.Info("air quality grid fetcher stopped")
}

func (a *AirQualityGridFetcher) update(ctx context.Context) {
	runs, err := a.source.FetchAirQualityRuns(ctx)
	if errors.Is(err, context.Canceled) {
		return
	}
	if err != nil {
		slog.Error("failed to list air quality model runs", "err", err)
		return
	}
	if len(runs) == 0 {
		slog.Warn("FMI lists no air quality model runs")
		return
	}
	latest := runs[len(runs)-1]
	held := a.feed.Grid()
	if held != nil && held.Origin.Equal(latest.Origin) {
		return
	}

	began := time.Now()
	started := a.now()
	from := started.UTC().Truncate(time.Hour).Add(-AirQualityGridPast)
	run, err := a.source.FetchAirQualityRun(ctx, latest, maxTime(from, latest.Start), latest.End)
	if errors.Is(err, context.Canceled) {
		return
	}
	if err != nil {
		slog.Error("failed to fetch air quality model run", "err", err, "origin", latest.Origin)
		return
	}
	grid := run.IndexGrid()
	grid.FetchedAt = started

	if latest.Start.After(from) {
		switch {
		case held != nil:
			grid.Fill(held, from)
		case len(runs) > 1:
			prev := runs[len(runs)-2]
			earlier, err := a.source.FetchAirQualityRun(ctx, prev, maxTime(from, prev.Start), latest.Start.Add(-time.Hour))
			if err != nil {
				slog.Warn("failed to fetch the hours before the air quality model run", "err", err, "origin", prev.Origin)
				break
			}
			grid.Fill(earlier.IndexGrid(), from)
		}
	}

	a.feed.Set(grid)
	slog.Info("air quality model run fetched",
		"origin", latest.Origin,
		"hours", len(grid.Hours),
		"duration_ms", time.Since(began).Milliseconds(),
	)
}

func maxTime(a, b time.Time) time.Time {
	if a.After(b) {
		return a
	}
	return b
}
