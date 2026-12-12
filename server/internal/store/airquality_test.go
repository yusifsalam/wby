package store

import (
	"context"
	"strings"
	"testing"
	"time"

	"wby/internal/airquality"
)

func TestAirQualityRoundTrip(t *testing.T) {
	s := testStore(t)
	ctx := context.Background()
	t.Cleanup(func() { s.pool.Exec(ctx, `DELETE FROM air_quality_stations WHERE name LIKE 'T_%'`) })

	f := func(v float64) *float64 { return &v }
	now := time.Now().UTC().Truncate(time.Hour)
	// In the Gulf of Bothnia, far from any real station.
	lat, lon := 63.5, 20.0
	err := s.UpsertAirQuality(ctx, []airquality.StationObservations{
		{
			Station: airquality.Station{FMISID: 990001, Name: "T_near", Lat: lat + 0.01, Lon: lon},
			Observations: []airquality.Observation{
				{Time: now.Add(-2 * time.Hour), Index: airquality.Fair, Concentrations: airquality.Concentrations{PM10: f(60)}},
				{Time: now.Add(-time.Hour), Index: airquality.Satisfactory, Concentrations: airquality.Concentrations{PM10: f(30), O3: f(55)}},
				{Time: now, Concentrations: airquality.Concentrations{PM10: f(12)}},
				{Time: now.Add(-3 * 24 * time.Hour), Index: airquality.Poor},
			},
		},
		{
			Station:      airquality.Station{FMISID: 990002, Name: "T_far", Lat: lat + 0.05, Lon: lon},
			Observations: []airquality.Observation{{Time: now.Add(-time.Hour), Index: airquality.Good, Concentrations: airquality.Concentrations{PM25: f(2)}}},
		},
		{
			Station:      airquality.Station{FMISID: 990003, Name: "T_stale", Lat: lat, Lon: lon},
			Observations: []airquality.Observation{{Time: now.Add(-6 * time.Hour), Index: airquality.Good}},
		},
		{
			Station:      airquality.Station{FMISID: 990004, Name: "T_outside", Lat: lat + 1, Lon: lon},
			Observations: []airquality.Observation{{Time: now, Index: airquality.Good}},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	err = s.UpsertAirQuality(ctx, []airquality.StationObservations{{
		Station:      airquality.Station{FMISID: 990001, Name: "T_near", Lat: lat + 0.01, Lon: lon},
		Observations: []airquality.Observation{{Time: now.Add(-time.Hour), Concentrations: airquality.Concentrations{PM10: f(31)}}},
	}})
	if err != nil {
		t.Fatal(err)
	}

	near, err := s.AirQualityNear(ctx, lat, lon, 10, now.Add(-3*time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	if len(near) != 2 || near[0].Name != "T_near" || near[1].Name != "T_far" {
		t.Fatalf("near = %+v, want T_near then T_far", near)
	}
	got := near[0]
	if got.Index != airquality.Satisfactory || !got.Time.Equal(now.Add(-time.Hour)) {
		t.Errorf("newest indexed hour = %v index %d", got.Time, got.Index)
	}
	if got.PM10 == nil || *got.PM10 != 31 || got.O3 == nil || *got.O3 != 55 || got.PM25 != nil {
		t.Errorf("concentrations = pm10 %v o3 %v pm25 %v", got.PM10, got.O3, got.PM25)
	}
	if got.DistanceKm < 1.0 || got.DistanceKm > 1.3 {
		t.Errorf("distance = %.2f km, want about 1.1", got.DistanceKm)
	}

	readings := func(from, to time.Time) map[string]airquality.Reading {
		t.Helper()
		all, err := s.AirQualityReadings(ctx, from, to)
		if err != nil {
			t.Fatal(err)
		}
		out := map[string]airquality.Reading{}
		for _, r := range all {
			if strings.HasPrefix(r.Name, "T_") {
				out[r.Name] = r
			}
		}
		return out
	}
	latest := readings(now.Add(-3*time.Hour), now)
	if len(latest) != 3 || latest["T_stale"].Name != "" {
		t.Errorf("readings of the last 3 h = %+v, want T_near, T_far and T_outside", latest)
	}
	if r := latest["T_near"]; r.Index != airquality.Satisfactory || !r.Time.Equal(now.Add(-time.Hour)) {
		t.Errorf("T_near reading = %v index %d, want the newest indexed hour", r.Time, r.Index)
	}
	if r := latest["T_outside"]; r.Lat != lat+1 || r.Lon != lon {
		t.Errorf("T_outside at %v, %v", r.Lat, r.Lon)
	}
	hour := readings(now.Add(-2*time.Hour), now.Add(-2*time.Hour))
	if len(hour) != 1 || hour["T_near"].Index != airquality.Fair {
		t.Errorf("readings of one hour = %+v, want T_near fair", hour)
	}

	if _, err := s.PruneAirQuality(ctx); err != nil {
		t.Fatal(err)
	}
	var old int
	if err := s.pool.QueryRow(ctx,
		`SELECT COUNT(*) FROM air_quality_observations WHERE fmisid = 990001 AND observed_at < NOW() - INTERVAL '2 days'`,
	).Scan(&old); err != nil || old != 0 {
		t.Errorf("old rows after prune = %d, %v", old, err)
	}
}
