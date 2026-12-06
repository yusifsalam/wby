package weather

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/warnings"
)

type fakeWarningsStore struct {
	place  []warnings.PlaceWarning
	active []warnings.Alert
	radius float64
}

func (f *fakeWarningsStore) WarningsAt(ctx context.Context, lat, lon, marineRadius float64) ([]warnings.PlaceWarning, error) {
	f.radius = marineRadius
	return f.place, nil
}

func (f *fakeWarningsStore) ActiveWarnings(ctx context.Context) ([]warnings.Alert, error) {
	return f.active, nil
}

func TestGetWarnings(t *testing.T) {
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	ctx := context.Background()
	if _, err := svc.GetWarnings(ctx, testLat, testLon); !errors.Is(err, ErrWarningsDisabled) {
		t.Fatalf("err = %v, want ErrWarningsDisabled", err)
	}
	if _, err := svc.GetWarningsMap(ctx); !errors.Is(err, ErrWarningsDisabled) {
		t.Fatalf("map err = %v, want ErrWarningsDisabled", err)
	}

	at := time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC)
	sea := warnings.Alert{ID: "sea", Event: "seaWind", Severity: warnings.Orange, Onset: at}
	land := warnings.Alert{ID: "land", Event: "wind", Severity: warnings.Yellow, Onset: at}
	store := &fakeWarningsStore{
		place:  []warnings.PlaceWarning{{Alert: sea}, {Alert: land}},
		active: []warnings.Alert{sea, land},
	}
	feed := &warnings.Feed{}
	svc.SetWarnings(store, feed)

	resp, err := svc.GetWarnings(ctx, testLat, testLon)
	if err != nil {
		t.Fatal(err)
	}
	if len(resp.Warnings) != 2 || resp.Warnings[0].ID != "land" || resp.Timezone != DefaultPlaceTimezone || !resp.UpdatedAt.IsZero() {
		t.Errorf("response = %+v", resp)
	}
	if store.radius != 10_000 {
		t.Errorf("marine radius = %v", store.radius)
	}

	feed.Set(at, at.Add(time.Minute))
	m, err := svc.GetWarningsMap(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Warnings) != 2 || m.Warnings[0].ID != "land" || !m.UpdatedAt.Equal(at) {
		t.Errorf("map = %+v", m)
	}

	if _, err := svc.GetWarnings(ctx, 48.85, 2.35); !errors.Is(err, ErrOutOfCoverage) {
		t.Errorf("outside Finland: err = %v, want ErrOutOfCoverage", err)
	}
}
