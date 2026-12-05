package store

import (
	"context"
	"testing"
	"time"

	"wby/internal/aurora"
	"wby/internal/weather"
)

func TestRIndexRoundTrip(t *testing.T) {
	s := testStore(t)
	ctx := context.Background()
	t.Cleanup(func() { s.pool.Exec(ctx, `DELETE FROM aurora_rindex WHERE station LIKE 'T_%'`) })

	now := time.Now().UTC().Truncate(5 * time.Minute)
	err := s.UpsertRIndex(ctx, []aurora.RValue{
		{Station: "T_A", Time: now.Add(-10 * time.Minute), R: 12},
		{Station: "T_A", Time: now.Add(-5 * time.Minute), R: 15},
		{Station: "T_B", Time: now.Add(-5 * time.Minute), R: 40},
		{Station: "T_A", Time: now.Add(-8 * 24 * time.Hour), R: 99},
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := s.UpsertRIndex(ctx, []aurora.RValue{{Station: "T_A", Time: now.Add(-5 * time.Minute), R: 16}}); err != nil {
		t.Fatal(err)
	}

	latest, err := s.LatestRIndexTime(ctx)
	if err != nil || latest.Before(now.Add(-5*time.Minute)) {
		t.Fatalf("latest = %v, %v", latest, err)
	}
	values, err := s.RIndexSince(ctx, now.Add(-15*time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	var mine []aurora.RValue
	for _, v := range values {
		if v.Station == "T_A" || v.Station == "T_B" {
			mine = append(mine, v)
		}
	}
	if len(mine) != 3 || mine[0].R != 12 || mine[1].Station != "T_A" || mine[1].R != 16 || mine[2].R != 40 {
		t.Fatalf("values = %+v", mine)
	}

	if _, err := s.PruneRIndex(ctx); err != nil {
		t.Fatal(err)
	}
	old, err := s.RIndexSince(ctx, now.Add(-9*24*time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	for _, v := range old {
		if v.Station == "T_A" && v.R == 99 {
			t.Fatal("prune kept a value older than a week")
		}
	}
}

func TestHourlyForecastLowCloudRoundTrip(t *testing.T) {
	s := testStore(t)
	ctx := context.Background()
	const lat, lon = 1.23, 4.56
	t.Cleanup(func() {
		s.pool.Exec(ctx, `DELETE FROM hourly_forecasts WHERE grid_lat = $1 AND grid_lon = $2`, lat, lon)
	})

	at := time.Now().UTC().Truncate(time.Hour).Add(time.Hour)
	total, low := 90.0, 35.0
	if err := s.UpsertHourlyForecasts(ctx, lat, lon, []weather.HourlyForecast{{Time: at, CloudCover: &total, LowCloud: &low}}); err != nil {
		t.Fatal(err)
	}
	got, err := s.GetHourlyForecasts(ctx, lat, lon, at, 1)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 1 || got[0].LowCloud == nil || *got[0].LowCloud != 35 {
		t.Fatalf("hourly = %+v", got)
	}
}
