package weather

import (
	"context"
	"errors"
	"math"
	"testing"
	"time"

	"wby/internal/aurora"
)

// latOvation holds each grid point's latitude as its probability, over
// 58–72°N and 18–30°E.
func latOvation(observed, forecast time.Time) *aurora.Ovation {
	o := &aurora.Ovation{ObservedAt: observed, ForecastAt: forecast, MinLat: 58, MinLon: 18, Lats: 15, Lons: 13}
	for r := range o.Lats {
		for range o.Lons {
			o.Values = append(o.Values, float64(o.MinLat+r))
		}
	}
	return o
}

func TestAuroraMapAtNight(t *testing.T) {
	at := time.Date(2026, 12, 5, 22, 0, 0, 0, time.UTC)
	m := auroraMap(latOvation(at, at.Add(30*time.Minute)))
	g := m.Grid
	if g.Rows != 130 || g.Cols != 135 || len(g.Values) != g.Rows*g.Cols {
		t.Fatalf("grid %dx%d with %d values", g.Rows, g.Cols, len(g.Values))
	}
	if top := g.Values[0]; math.Abs(float64(top)-auroraMapMaxLat) > 1e-3 {
		t.Errorf("row 0 = %v, want the northern edge", top)
	}
	if bottom := g.Values[(g.Rows-1)*g.Cols]; math.Abs(float64(bottom)-auroraMapMinLat) > 1e-3 {
		t.Errorf("last row = %v, want the southern edge", bottom)
	}
	if east := g.Values[g.Cols-1]; !math.IsNaN(float64(east)) {
		t.Errorf("east of the OVATION grid = %v, want masked", east)
	}
	if math.Abs(m.Max-auroraMapMaxLat) > 1e-3 {
		t.Errorf("max = %v", m.Max)
	}
}

func TestAuroraMapFadesInDaylight(t *testing.T) {
	at := time.Date(2026, 6, 21, 10, 0, 0, 0, time.UTC)
	m := auroraMap(latOvation(at, at))
	for i, v := range m.Grid.Values {
		if v != 0 && !math.IsNaN(float64(v)) {
			t.Fatalf("cell %d = %v in midsummer daylight, want 0", i, v)
		}
	}
	if m.Max != 0 {
		t.Errorf("max = %v", m.Max)
	}
}

func TestGetAuroraMap(t *testing.T) {
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	if _, err := svc.GetAuroraMap(context.Background()); !errors.Is(err, ErrAuroraDisabled) {
		t.Fatalf("no feed: err = %v", err)
	}
	feed := &aurora.Feed{}
	svc.SetAurora(fakeAuroraStore{}, feed)
	if _, err := svc.GetAuroraMap(context.Background()); !errors.Is(err, ErrAuroraDisabled) {
		t.Fatalf("no OVATION yet: err = %v", err)
	}
	now := time.Now()
	feed.SetOvation(*latOvation(now.Add(-time.Hour), now.Add(-30*time.Minute)))
	if _, err := svc.GetAuroraMap(context.Background()); !errors.Is(err, ErrAuroraMapStale) {
		t.Fatalf("hour-old OVATION: err = %v", err)
	}
	feed.SetOvation(*latOvation(now.Add(-5*time.Minute), now.Add(25*time.Minute)))
	if m, err := svc.GetAuroraMap(context.Background()); err != nil || m.Grid == nil {
		t.Fatalf("fresh OVATION: %v, %v", m, err)
	}
}
