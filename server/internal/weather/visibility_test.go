package weather

import (
	"context"
	"errors"
	"testing"
	"time"
)

type fakeVisibilityFMI struct {
	fakeFMI
	values []TimeValue
	err    error
}

func (f *fakeVisibilityFMI) FetchVisibilityForecast(ctx context.Context, lat, lon float64, start, end time.Time) ([]TimeValue, error) {
	return f.values, f.err
}

type fakeVisibilityStore struct {
	fakeStore
	byStation map[int][]TimeValue
}

func (f *fakeVisibilityStore) NearestStations(ctx context.Context, lat, lon, radiusKm float64, limit int) ([]StationDistance, error) {
	return []StationDistance{
		{Station: Station{FMISID: 1, Name: "Near"}, DistanceKM: 2},
		{Station: Station{FMISID: 2, Name: "Far"}, DistanceKM: 9},
	}, nil
}

func (f *fakeVisibilityStore) HourlyVisibility(ctx context.Context, fmisids []int, from, to time.Time) (map[int][]TimeValue, error) {
	return f.byStation, nil
}

func TestHourlyForecastCarriesHarmonieVisibility(t *testing.T) {
	start := startOfLocalDay(time.Now(), DefaultPlaceTimezone).UTC()
	fmi := &fakeVisibilityFMI{values: []TimeValue{{Time: start.Add(2 * time.Hour), Value: 12000}}}
	svc := NewService(&fakeStore{station: testStation}, fmi, time.Minute)

	res, err := svc.GetHourlyForecast(context.Background(), testLat, testLon)
	if err != nil {
		t.Fatal(err)
	}
	var withValue int
	for _, h := range res.Hourly {
		if h.Visibility == nil {
			continue
		}
		withValue++
		if !h.Time.Equal(start.Add(2*time.Hour)) || *h.Visibility != 12000 {
			t.Errorf("visibility %v at %v, want 12000 at %v", *h.Visibility, h.Time, start.Add(2*time.Hour))
		}
	}
	if withValue != 1 {
		t.Errorf("%d hours carry visibility, want 1", withValue)
	}
}

func TestApplyVisibilityKeepsStoredValuesWhenFetchFails(t *testing.T) {
	at := time.Date(2026, 11, 28, 12, 0, 0, 0, time.UTC)
	stored := 8000.0
	hourly := []HourlyForecast{{Time: at}, {Time: at.Add(time.Hour)}}
	persisted := []HourlyForecast{{Time: at, Visibility: &stored}}

	applyVisibility(hourly, nil, persisted)
	if hourly[0].Visibility == nil || *hourly[0].Visibility != stored {
		t.Errorf("hour 0 visibility = %v, want the stored %v", hourly[0].Visibility, stored)
	}
	if hourly[1].Visibility != nil {
		t.Errorf("hour 1 visibility = %v, want nil", *hourly[1].Visibility)
	}

	fresh := map[time.Time]float64{at.Add(time.Hour): 30000}
	hourly = []HourlyForecast{{Time: at}, {Time: at.Add(time.Hour)}}
	applyVisibility(hourly, fresh, persisted)
	if hourly[0].Visibility != nil {
		t.Errorf("hour 0 visibility = %v after a successful fetch, want nil", *hourly[0].Visibility)
	}
	if hourly[1].Visibility == nil || *hourly[1].Visibility != 30000 {
		t.Errorf("hour 1 visibility = %v, want 30000", hourly[1].Visibility)
	}
}

func TestVisibilityForecastFailureDoesNotFailHourly(t *testing.T) {
	fmi := &fakeVisibilityFMI{err: errors.New("FMI returned 503")}
	svc := NewService(&fakeStore{station: testStation}, fmi, time.Minute)
	res, err := svc.GetHourlyForecast(context.Background(), testLat, testLon)
	if err != nil {
		t.Fatalf("GetHourlyForecast failed on a visibility error: %v", err)
	}
	if len(res.Hourly) == 0 {
		t.Fatal("no hours")
	}
}

func TestObservedVisibilityPicksNearestStationWithData(t *testing.T) {
	hour := startOfLocalDay(time.Now(), DefaultPlaceTimezone)
	store := &fakeVisibilityStore{
		fakeStore: fakeStore{station: testStation},
		byStation: map[int][]TimeValue{2: {{Time: hour, Value: 20000}}},
	}
	svc := NewService(store, &fakeFMI{}, time.Minute)

	res, err := svc.GetHourlyForecast(context.Background(), testLat, testLon)
	if err != nil {
		t.Fatal(err)
	}
	obs := res.ObservedVisibility
	if obs == nil {
		t.Fatal("no observed visibility")
	}
	if obs.Station.Name != "Far" || len(obs.Hourly) != 1 || obs.Hourly[0].Value != 20000 {
		t.Errorf("got %q with %v, want Far with one 20000 value", obs.Station.Name, obs.Hourly)
	}
}
