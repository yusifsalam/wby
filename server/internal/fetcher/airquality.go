package fetcher

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"wby/internal/airquality"
)

const (
	AirQualityInterval = 15 * time.Minute
	// airQualityWindow is how far back each poll asks, to pick up hours
	// stations publish late; the first poll asks for airQualityFirstWindow.
	airQualityWindow      = 6 * time.Hour
	airQualityFirstWindow = 24 * time.Hour
)

type AirQualitySource interface {
	FetchAirQualityObservations(ctx context.Context, since time.Time) ([]airquality.StationObservations, error)
}

type AirQualityStore interface {
	UpsertAirQuality(ctx context.Context, stations []airquality.StationObservations) error
	PruneAirQuality(ctx context.Context) (int64, error)
}

type AirQualityFetcher struct {
	source AirQualitySource
	store  AirQualityStore

	mu        sync.Mutex
	fetchedAt time.Time
}

func NewAirQualityFetcher(source AirQualitySource, store AirQualityStore) *AirQualityFetcher {
	return &AirQualityFetcher{source: source, store: store}
}

// FetchedAt is when station observations were last fetched and stored; zero
// when not since the process started.
func (a *AirQualityFetcher) FetchedAt() time.Time {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.fetchedAt
}

// RunLoop keeps the stored station observations in step with FMI.
func (a *AirQualityFetcher) RunLoop(ctx context.Context) {
	slog.Info("air quality fetcher starting", "interval", AirQualityInterval.String())
	runEvery(ctx, AirQualityInterval, a.update)
	slog.Info("air quality fetcher stopped")
}

func (a *AirQualityFetcher) update(ctx context.Context) {
	now := time.Now()
	window := airQualityWindow
	if a.FetchedAt().IsZero() {
		window = airQualityFirstWindow
	}
	stations, err := a.source.FetchAirQualityObservations(ctx, now.Add(-window))
	if errors.Is(err, context.Canceled) {
		return
	}
	if err != nil {
		slog.Error("failed to fetch air quality observations from FMI", "err", err)
		return
	}
	if err := a.store.UpsertAirQuality(ctx, stations); err != nil {
		slog.Error("failed to store air quality observations", "err", err)
		return
	}
	a.mu.Lock()
	a.fetchedAt = now
	a.mu.Unlock()

	pruned, err := a.store.PruneAirQuality(ctx)
	if err != nil {
		slog.Warn("failed to prune air quality observations", "err", err)
	}
	hours := 0
	for _, st := range stations {
		hours += len(st.Observations)
	}
	slog.Info("air quality observations updated", "stations", len(stations), "hours", hours, "pruned", pruned)
}
