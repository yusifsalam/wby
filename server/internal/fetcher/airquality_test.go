package fetcher

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/airquality"
)

type airQualitySourceStub struct {
	stations []airquality.StationObservations
	err      error
	since    []time.Time
}

func (s *airQualitySourceStub) FetchAirQualityObservations(ctx context.Context, since time.Time) ([]airquality.StationObservations, error) {
	s.since = append(s.since, since)
	return s.stations, s.err
}

type airQualityStoreStub struct {
	sets   [][]airquality.StationObservations
	prunes int
	err    error
}

func (s *airQualityStoreStub) UpsertAirQuality(ctx context.Context, stations []airquality.StationObservations) error {
	if s.err != nil {
		return s.err
	}
	s.sets = append(s.sets, stations)
	return nil
}

func (s *airQualityStoreStub) PruneAirQuality(ctx context.Context) (int64, error) {
	s.prunes++
	return 0, nil
}

func TestAirQualityFetcherUpdate(t *testing.T) {
	source := &airQualitySourceStub{stations: []airquality.StationObservations{{
		Station:      airquality.Station{FMISID: 100662, Name: "Helsinki Kallio 2"},
		Observations: []airquality.Observation{{Time: time.Now().Truncate(time.Hour), Index: airquality.Good}},
	}}}
	store := &airQualityStoreStub{err: errors.New("database down")}
	a := NewAirQualityFetcher(source, store)
	ctx := context.Background()

	a.update(ctx)
	if !a.FetchedAt().IsZero() || store.prunes != 0 {
		t.Fatalf("a failed store counted as a fetch: at %v, prunes %d", a.FetchedAt(), store.prunes)
	}

	store.err = nil
	a.update(ctx)
	if a.FetchedAt().IsZero() || len(store.sets) != 1 || store.prunes != 1 {
		t.Fatalf("after a good poll: at %v, sets %d, prunes %d", a.FetchedAt(), len(store.sets), store.prunes)
	}
	fetched := a.FetchedAt()

	source.err = errors.New("fmi down")
	a.update(ctx)
	if !a.FetchedAt().Equal(fetched) || len(store.sets) != 1 {
		t.Fatalf("a failed fetch changed state: at %v, sets %d", a.FetchedAt(), len(store.sets))
	}

	if len(source.since) != 3 {
		t.Fatalf("polls = %d, want 3", len(source.since))
	}
	firstWindow := time.Since(source.since[0])
	retryWindow := time.Since(source.since[1])
	laterWindow := time.Since(source.since[2])
	if firstWindow < 23*time.Hour || retryWindow < 23*time.Hour {
		t.Errorf("windows before the first success = %v, %v, want 24 h", firstWindow, retryWindow)
	}
	if laterWindow > 7*time.Hour || laterWindow < 5*time.Hour {
		t.Errorf("window after a success = %v, want 6 h", laterWindow)
	}
}

func TestAirQualityFetcherIgnoresCancellation(t *testing.T) {
	source := &airQualitySourceStub{err: context.Canceled}
	store := &airQualityStoreStub{}
	a := NewAirQualityFetcher(source, store)
	a.update(context.Background())
	if len(store.sets) != 0 || !a.FetchedAt().IsZero() {
		t.Error("a cancelled fetch reached the store")
	}
}
