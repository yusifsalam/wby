package weather

import (
	"context"
	"errors"
	"math"
	"testing"
	"time"

	"wby/internal/airquality"
)

type fakeReadingStore struct {
	from, to time.Time
	calls    int
	readings []airquality.Reading
}

func (f *fakeReadingStore) AirQualityReadings(_ context.Context, from, to time.Time) ([]airquality.Reading, error) {
	f.from, f.to = from, to
	f.calls++
	return f.readings, nil
}

func TestGetAirQualityMap(t *testing.T) {
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	ctx := context.Background()
	if _, err := svc.GetAirQualityMap(ctx, time.Time{}); !errors.Is(err, ErrAirQualityDisabled) {
		t.Fatalf("err = %v, want ErrAirQualityDisabled", err)
	}

	feed := &airquality.GridFeed{}
	readings := &fakeReadingStore{readings: []airquality.Reading{{Station: airquality.Station{Name: "Kallio 2"}}}}
	svc.SetAirQualityMap(feed, readings)
	if _, err := svc.GetAirQualityMap(ctx, time.Time{}); !errors.Is(err, ErrAirQualityMapUnavailable) {
		t.Fatalf("err before the first grid = %v, want ErrAirQualityMapUnavailable", err)
	}

	current := time.Now().UTC().Truncate(time.Hour)
	origin := current.Add(-5 * time.Hour)
	feed.Set(&airquality.IndexGrid{
		Origin: origin,
		Rows:   2,
		Cols:   2,
		MinLat: 60,
		MaxLat: 60.1,
		MinLon: 24,
		MaxLon: 24.1,
		Hours: map[time.Time][]float32{
			current.Add(-time.Hour): {1, 1, 1, 1},
			current:                 {1.5, 1.6, 2.5, 2.99},
			current.Add(time.Hour):  {3, 3, 3, 3},
		},
	})

	m, err := svc.GetAirQualityMap(ctx, time.Time{})
	if err != nil {
		t.Fatal(err)
	}
	if !m.Time.Equal(current) || !m.Origin.Equal(origin) {
		t.Errorf("map for %v from run %v, want %v from %v", m.Time, m.Origin, current, origin)
	}
	want := []float32{2.505, 2.995, 1.505, 1.605}
	for i, v := range m.Grid.Values {
		if math.Abs(float64(v-want[i])) > 1e-5 {
			t.Errorf("grid values = %v, want %v: northern row first, mid-step", m.Grid.Values, want)
			break
		}
	}
	if len(m.Stations) != 1 || !readings.to.After(readings.from.Add(2*time.Hour)) {
		t.Errorf("current hour asked readings from %v to %v, got %d stations", readings.from, readings.to, len(m.Stations))
	}

	past := current.Add(-time.Hour)
	if _, err := svc.GetAirQualityMap(ctx, past.Add(20*time.Minute)); err != nil {
		t.Fatal(err)
	}
	if !readings.from.Equal(past) || !readings.to.Equal(past) {
		t.Errorf("past hour asked readings from %v to %v, want %v", readings.from, readings.to, past)
	}

	calls := readings.calls
	m, err = svc.GetAirQualityMap(ctx, current.Add(time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	if readings.calls != calls || m.Stations != nil {
		t.Errorf("a future hour has stations: %v", m.Stations)
	}

	if _, err := svc.GetAirQualityMap(ctx, current.Add(5*time.Hour)); !errors.Is(err, ErrAirQualityMapUnavailable) {
		t.Errorf("err for an hour the grid lacks = %v, want ErrAirQualityMapUnavailable", err)
	}
}
