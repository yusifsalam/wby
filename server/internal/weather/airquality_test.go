package weather

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/airquality"
)

type fakeAirQualityStore struct {
	near   []airquality.NearStation
	err    error
	radius float64
	since  time.Time
}

func (f *fakeAirQualityStore) AirQualityNear(ctx context.Context, lat, lon, radiusKm float64, since time.Time) ([]airquality.NearStation, error) {
	f.radius, f.since = radiusKm, since
	return f.near, f.err
}

type fakeAirQualityForecast struct {
	hours    []airquality.Hour
	err      error
	calls    int
	lat, lon float64
}

func (f *fakeAirQualityForecast) FetchAirQualityForecast(ctx context.Context, lat, lon float64) ([]airquality.Hour, error) {
	f.calls++
	f.lat, f.lon = lat, lon
	return f.hours, f.err
}

func aqPtr(v float64) *float64 { return &v }

// modelHours is a forecast from two hours ago for n hours: ozone just over
// the satisfactory bound, with one hour of poor street dust at offset +5.
func modelHours(now time.Time, n int) []airquality.Hour {
	start := now.UTC().Truncate(time.Hour).Add(-2 * time.Hour)
	hours := make([]airquality.Hour, n)
	for i := range hours {
		hours[i] = airquality.Hour{
			Time:           start.Add(time.Duration(i) * time.Hour),
			Concentrations: airquality.Concentrations{PM25: aqPtr(2), PM10: aqPtr(5), O3: aqPtr(65)},
		}
	}
	if n > 7 {
		hours[7].PM10 = aqPtr(120)
	}
	return hours
}

func TestGetAirQualityDisabledAndCoverage(t *testing.T) {
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	ctx := context.Background()
	if _, err := svc.GetAirQuality(ctx, testLat, testLon); !errors.Is(err, ErrAirQualityDisabled) {
		t.Fatalf("err = %v, want ErrAirQualityDisabled", err)
	}
	svc.SetAirQuality(&fakeAirQualityStore{}, &fakeAirQualityForecast{})
	if _, err := svc.GetAirQuality(ctx, 48.85, 2.35); !errors.Is(err, ErrOutOfCoverage) {
		t.Fatalf("err = %v, want ErrOutOfCoverage", err)
	}
}

func TestGetAirQualityFromStation(t *testing.T) {
	now := time.Now()
	observed := now.UTC().Truncate(time.Hour).Add(-time.Hour)
	store := &fakeAirQualityStore{near: []airquality.NearStation{
		{
			Station:    airquality.Station{FMISID: 100662, Name: "Helsinki Kallio 2"},
			DistanceKm: 1.4,
			Observation: airquality.Observation{
				Time:           observed,
				Index:          airquality.Satisfactory,
				Concentrations: airquality.Concentrations{PM25: aqPtr(3), O3: aqPtr(61.1)},
			},
		},
		{Station: airquality.Station{FMISID: 100742, Name: "Helsinki Mannerheimintie"}, DistanceKm: 2.5,
			Observation: airquality.Observation{Time: observed, Index: airquality.Good}},
	}}
	forecast := &fakeAirQualityForecast{hours: modelHours(now, 60)}
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	svc.SetAirQuality(store, forecast)

	resp, err := svc.GetAirQuality(context.Background(), 60.187, 24.951)
	if err != nil {
		t.Fatal(err)
	}
	if resp.Station == nil || resp.Station.FMISID != 100662 {
		t.Fatalf("station = %+v, want the nearest", resp.Station)
	}
	if resp.Current.Index != airquality.Satisfactory || resp.Current.Dominant != airquality.O3 || !resp.Current.Time.Equal(observed) {
		t.Errorf("current = %+v", resp.Current)
	}
	if store.radius != airQualityStationRadiusKm || now.Sub(store.since) < airQualityObservationMaxAge-time.Minute {
		t.Errorf("store asked with radius %v since %v", store.radius, store.since)
	}
	if forecast.lat < 60.19 || forecast.lat > 60.21 || forecast.lon < 24.99 || forecast.lon > 25.01 {
		t.Errorf("forecast fetched at %v, %v, want the 0.1° cell 60.2, 25.0", forecast.lat, forecast.lon)
	}
	if len(resp.Hourly) != 58 || !resp.Hourly[0].Time.Equal(now.UTC().Truncate(time.Hour)) {
		t.Fatalf("hourly = %d from %v, want 58 from the current hour", len(resp.Hourly), resp.Hourly[0].Time)
	}
	if h := resp.Hourly[5]; h.Index != airquality.Poor || h.Dominant != airquality.PM10 {
		t.Errorf("dusty hour = %+v", h)
	}
	if resp.Timezone != DefaultPlaceTimezone || resp.ForecastFetchedAt.IsZero() {
		t.Errorf("timezone %q, fetched at %v", resp.Timezone, resp.ForecastFetchedAt)
	}

	if _, err := svc.GetAirQuality(context.Background(), 60.21, 24.96); err != nil {
		t.Fatal(err)
	}
	if forecast.calls != 1 {
		t.Errorf("forecast fetched %d times for one cell, want 1", forecast.calls)
	}
}

func TestGetAirQualityFromModel(t *testing.T) {
	now := time.Now()
	forecast := &fakeAirQualityForecast{hours: modelHours(now, 30)}
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	svc.SetAirQuality(&fakeAirQualityStore{}, forecast)

	resp, err := svc.GetAirQuality(context.Background(), 68.9, 27.0)
	if err != nil {
		t.Fatal(err)
	}
	if resp.Station != nil {
		t.Fatalf("station = %+v, want none", resp.Station)
	}
	if resp.Current.Index != airquality.Satisfactory || resp.Current.Dominant != airquality.O3 ||
		!resp.Current.Time.Equal(now.UTC().Truncate(time.Hour)) {
		t.Errorf("current = %+v, want the model's current hour", resp.Current)
	}
}

func TestGetAirQualityWhenForecastFails(t *testing.T) {
	now := time.Now()
	forecast := &fakeAirQualityForecast{err: errors.New("fmi down")}
	store := &fakeAirQualityStore{}
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	svc.SetAirQuality(store, forecast)
	ctx := context.Background()

	if _, err := svc.GetAirQuality(ctx, testLat, testLon); !errors.Is(err, ErrAirQualityUnavailable) {
		t.Fatalf("err = %v, want ErrAirQualityUnavailable", err)
	}

	store.near = []airquality.NearStation{{
		Station:     airquality.Station{FMISID: 100662},
		Observation: airquality.Observation{Time: now.Add(-time.Hour), Index: airquality.Good},
	}}
	resp, err := svc.GetAirQuality(ctx, testLat, testLon)
	if err != nil {
		t.Fatal(err)
	}
	if resp.Station == nil || len(resp.Hourly) != 0 || len(resp.Days) != 0 || !resp.ForecastFetchedAt.IsZero() {
		t.Errorf("resp = %+v, want the station alone", resp)
	}
	if resp.Current.Dominant != "" {
		t.Errorf("dominant = %q for an index without concentrations", resp.Current.Dominant)
	}
	if forecast.calls != 1 {
		t.Errorf("forecast fetched %d times within the retry delay, want 1", forecast.calls)
	}

	store.err = errors.New("database down")
	if _, err := svc.GetAirQuality(ctx, testLat, testLon); err == nil || errors.Is(err, ErrAirQualityUnavailable) {
		t.Errorf("err = %v, want the store's error", err)
	}
}

func TestAirQualityDays(t *testing.T) {
	loc := placeLocation(DefaultPlaceTimezone)
	start := time.Date(2026, 12, 6, 20, 0, 0, 0, time.UTC)
	reading := func(offset int, index airquality.Level, dominant airquality.Pollutant) AirQualityReading {
		return AirQualityReading{Time: start.Add(time.Duration(offset) * time.Hour), Index: index, Dominant: dominant}
	}
	var hourly []AirQualityReading
	for i := 0; i < 2; i++ {
		hourly = append(hourly, reading(i, airquality.Good, airquality.PM25))
	}
	for i := 2; i < 26; i++ {
		hourly = append(hourly, reading(i, airquality.Satisfactory, airquality.O3))
	}
	hourly[10] = reading(10, airquality.Fair, airquality.PM10)
	for i := 26; i < 29; i++ {
		hourly = append(hourly, reading(i, airquality.Poor, airquality.PM10))
	}

	days := airQualityDays(hourly, loc)
	if len(days) != 2 {
		t.Fatalf("got %d days, want 2 (a three-hour last day is left out)", len(days))
	}
	if !days[0].Date.Equal(time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC)) || days[0].Index != airquality.Good {
		t.Errorf("first day = %+v, want Dec 6 good (22:00 and 23:00 local)", days[0])
	}
	if !days[1].Date.Equal(time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC)) || days[1].Index != airquality.Fair || days[1].Dominant != airquality.PM10 {
		t.Errorf("second day = %+v, want Dec 7 fair from pm10", days[1])
	}

	if got := airQualityDays(hourly[:2], loc); len(got) != 1 {
		t.Errorf("a short only day was dropped: %+v", got)
	}
	if got := airQualityDays(nil, loc); len(got) != 0 {
		t.Errorf("days of nothing = %+v", got)
	}
}
