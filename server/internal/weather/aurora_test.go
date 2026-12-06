package weather

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/aurora"
)

var helsinkiGeomag = aurora.GeomagneticLatitude(testLat, testLon)

func TestAuroraNowInterpolatesBetweenStations(t *testing.T) {
	now := time.Date(2026, 12, 5, 20, 3, 0, 0, time.UTC)
	mark := now.Truncate(5 * time.Minute)
	values := []aurora.RValue{
		{Station: "TAR", Time: mark, R: 110},
		{Station: "HAN", Time: mark.Add(-5 * time.Minute), R: 140},
		{Station: "KEV", Time: mark, R: 400},
	}
	n := auroraNow(values, helsinkiGeomag, now)
	if n == nil {
		t.Fatal("no nowcast")
	}
	if len(n.Stations) != 2 || n.Stations[0].Station.Code != "HAN" || n.Stations[1].Station.Code != "TAR" {
		t.Fatalf("stations = %+v, want Hankasalmi north and Tartu south of Helsinki", n.Stations)
	}
	if n.Activity != aurora.High {
		t.Errorf("activity = %v, want high (both stations at or above their upper threshold)", n.Activity)
	}
	if !n.Time.Equal(mark.Add(-5 * time.Minute)) {
		t.Errorf("time = %v, want the older of the two values", n.Time)
	}
}

func TestAuroraNowSkipsStaleStations(t *testing.T) {
	now := time.Date(2026, 12, 5, 20, 3, 0, 0, time.UTC)
	values := []aurora.RValue{
		{Station: "TAR", Time: now.Add(-time.Hour), R: 200},
		{Station: "HAN", Time: now.Add(-time.Hour), R: 200},
		{Station: "KEV", Time: now.Add(-3 * time.Minute), R: 10},
	}
	n := auroraNow(values, helsinkiGeomag, now)
	if n == nil || len(n.Stations) != 1 || n.Stations[0].Station.Code != "KEV" {
		t.Fatalf("nowcast = %+v, want Kevo alone", n)
	}
	if n.Activity != aurora.None {
		t.Errorf("activity = %v, want none", n.Activity)
	}
	if auroraNow(values[:2], helsinkiGeomag, now) != nil {
		t.Error("only stale values should give no nowcast")
	}
}

func TestRIndexHistoryUsesNearestStation(t *testing.T) {
	now := time.Date(2026, 12, 5, 20, 0, 0, 0, time.UTC)
	values := []aurora.RValue{
		{Station: "HAN", Time: now.Add(-10 * time.Minute), R: 12},
		{Station: "KEV", Time: now.Add(-10 * time.Minute), R: 30},
		{Station: "HAN", Time: now.Add(-5 * time.Minute), R: 14},
	}
	h := rIndexHistory(values, helsinkiGeomag)
	if h == nil || h.Station.Code != "HAN" || len(h.Values) != 2 || h.Values[1].Value != 14 {
		t.Fatalf("history = %+v", h)
	}
	if rIndexHistory(nil, helsinkiGeomag) != nil {
		t.Error("no values should give no history")
	}
}

func kpSeries(start time.Time, periods int, kp float64) []aurora.KpPeriod {
	var out []aurora.KpPeriod
	for i := range periods {
		out = append(out, aurora.KpPeriod{Start: start.Add(time.Duration(i) * aurora.KpPeriodLength), Kp: kp, Predicted: true})
	}
	return out
}

func TestAuroraNights(t *testing.T) {
	loc, _ := time.LoadLocation(DefaultPlaceTimezone)
	now := time.Date(2026, 12, 5, 15, 10, 0, 0, time.UTC)
	kp := kpSeries(time.Date(2026, 12, 5, 0, 0, 0, 0, time.UTC), 16, 6)
	clouds := cloudForecast{}
	for h := now.Truncate(time.Hour); h.Before(now.Add(48 * time.Hour)); h = h.Add(time.Hour) {
		clouds[h] = 100
	}
	clear := time.Date(2026, 12, 5, 21, 0, 0, 0, time.UTC)
	clouds[clear] = 10
	clouds[clear.Add(time.Hour)] = 10

	nights := auroraNightsAt(kp, testLat, testLon, aurora.KpThreshold(helsinkiGeomag), now, loc, clouds)
	if len(nights) != 2 {
		t.Fatalf("got %d nights, want 2 (the Kp forecast ends on Dec 7 at 00 UTC)", len(nights))
	}
	tonight := nights[0]
	if !tonight.Date.Equal(time.Date(2026, 12, 5, 0, 0, 0, 0, time.UTC)) {
		t.Errorf("tonight is %v", tonight.Date)
	}
	if tonight.Activity != aurora.Low {
		t.Errorf("activity = %v, want low (Kp 6 against Helsinki's threshold of 5)", tonight.Activity)
	}
	if tonight.Chance != aurora.Low || tonight.BestHour == nil || !tonight.BestHour.Equal(clear) {
		t.Errorf("chance = %v at %v, want low at the first clear hour %v", tonight.Chance, tonight.BestHour, clear)
	}
	if tonight.DarkHours < 14 || len(tonight.Hours) != tonight.DarkHours {
		t.Errorf("dark hours %d with %d rated", tonight.DarkHours, len(tonight.Hours))
	}
	if h := tonight.Hours[0]; h.Time.Before(now.Truncate(time.Hour)) {
		t.Errorf("first hour %v lies in the past", h.Time)
	}
	second := nights[1]
	if second.Chance != aurora.None || second.BestHour != nil {
		t.Errorf("an overcast night rated %v at %v", second.Chance, second.BestHour)
	}
	if len(second.Hours) >= second.DarkHours {
		t.Errorf("the second night has %d dark hours, %d rated; the Kp forecast ends at midnight", second.DarkHours, len(second.Hours))
	}
}

func TestAuroraNightsSkipsAFinishedNight(t *testing.T) {
	loc, _ := time.LoadLocation(DefaultPlaceTimezone)
	now := time.Date(2026, 12, 6, 9, 30, 0, 0, time.UTC)
	kp := kpSeries(time.Date(2026, 12, 5, 0, 0, 0, 0, time.UTC), 32, 2)
	nights := auroraNightsAt(kp, testLat, testLon, 5, now, loc, nil)
	if len(nights) != 3 {
		t.Fatalf("got %d nights, want 3", len(nights))
	}
	if !nights[0].Date.Equal(time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC)) {
		t.Errorf("first night is %v; the night of Dec 5 has ended", nights[0].Date)
	}
}

func TestAuroraNightsInSummerHaveNoDarkHours(t *testing.T) {
	loc, _ := time.LoadLocation(DefaultPlaceTimezone)
	now := time.Date(2026, 6, 20, 15, 0, 0, 0, time.UTC)
	kp := kpSeries(time.Date(2026, 6, 20, 0, 0, 0, 0, time.UTC), 24, 9)
	nights := auroraNightsAt(kp, 69.9, 27.0, 0, now, loc, nil)
	if len(nights) == 0 {
		t.Fatal("expected nights")
	}
	for _, n := range nights {
		if n.DarkHours != 0 || n.Chance != aurora.None {
			t.Errorf("midsummer night in Utsjoki: %d dark hours, chance %v", n.DarkHours, n.Chance)
		}
	}
}

func TestAuroraNextHour(t *testing.T) {
	now := time.Date(2026, 12, 5, 20, 3, 0, 0, time.UTC)
	o := &aurora.Ovation{
		ObservedAt: now.Add(-5 * time.Minute), ForecastAt: now.Add(40 * time.Minute),
		MinLat: 59, MinLon: 23, Lats: 3, Lons: 3,
		Values: []float64{40, 40, 40, 40, 40, 40, 40, 40, 40},
	}
	clouds := cloudForecast{now.Add(40 * time.Minute).Truncate(time.Hour): 70}
	n := auroraNextHour(o, testLat, testLon, now, clouds)
	if n == nil || n.Probability != 40 || n.Activity != aurora.Medium || n.Chance != aurora.Low {
		t.Fatalf("next hour = %+v, want 40%%, medium, low under broken cloud", n)
	}
	if auroraNextHour(o, testLat, testLon, now.Add(time.Hour), clouds) != nil {
		t.Error("an hour-old OVATION grid should be ignored")
	}
}

type fakeAuroraStore struct {
	values []aurora.RValue
}

func (f fakeAuroraStore) RIndexSince(ctx context.Context, since time.Time) ([]aurora.RValue, error) {
	return f.values, nil
}

func TestGetAurora(t *testing.T) {
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	if _, err := svc.GetAurora(context.Background(), testLat, testLon); !errors.Is(err, ErrAuroraDisabled) {
		t.Fatalf("err = %v, want ErrAuroraDisabled", err)
	}

	now := time.Now()
	feed := &aurora.Feed{}
	feed.SetKp(kpSeries(now.Truncate(3*time.Hour), 24, 3))
	svc.SetAurora(fakeAuroraStore{values: []aurora.RValue{
		{Station: "HAN", Time: now.Add(-4 * time.Minute), R: 20},
		{Station: "TAR", Time: now.Add(-4 * time.Minute), R: 20},
	}}, feed)

	resp, err := svc.GetAurora(context.Background(), testLat, testLon)
	if err != nil {
		t.Fatal(err)
	}
	if resp.KpThreshold != 5 || resp.Timezone != DefaultPlaceTimezone {
		t.Errorf("threshold %d, timezone %q", resp.KpThreshold, resp.Timezone)
	}
	if resp.Now == nil || len(resp.Now.Stations) != 2 {
		t.Fatalf("now = %+v", resp.Now)
	}
	if resp.History == nil || len(resp.History.Values) != 1 {
		t.Errorf("history = %+v", resp.History)
	}
	if resp.NextHour != nil {
		t.Error("no OVATION grid yet, so no next hour")
	}
	if len(resp.Nights) == 0 {
		t.Error("expected nights from the Kp forecast")
	}
	if _, err := svc.GetAurora(context.Background(), 50, 10); !errors.Is(err, ErrOutOfCoverage) {
		t.Errorf("outside Finland: err = %v", err)
	}
}

func TestAuroraChanceNow(t *testing.T) {
	ctx := context.Background()
	svc := NewService(&fakeStore{station: testStation}, &fakeFMI{}, time.Minute)
	if _, err := svc.RecentRIndex(ctx); !errors.Is(err, ErrAuroraDisabled) {
		t.Fatalf("err = %v, want ErrAuroraDisabled", err)
	}

	now := time.Now()
	quiet := []aurora.RValue{
		{Station: "HAN", Time: now.Add(-4 * time.Minute), R: 1},
		{Station: "TAR", Time: now.Add(-4 * time.Minute), R: 1},
		{Station: "KEV", Time: now.Add(-time.Hour), R: 900},
	}
	svc.SetAurora(fakeAuroraStore{values: quiet}, &aurora.Feed{})
	values, err := svc.RecentRIndex(ctx)
	if err != nil || len(values) != len(quiet) {
		t.Fatalf("recent r-index = %v, %v", values, err)
	}
	if chance, err := svc.AuroraChanceNow(ctx, testLat, testLon, values, aurora.Low); err != nil || chance != aurora.None {
		t.Errorf("quiet stations: chance %v, err %v", chance, err)
	}
	if chance, err := svc.AuroraChanceNow(ctx, testLat, testLon, nil, aurora.Low); err != nil || chance != aurora.None {
		t.Errorf("no values: chance %v, err %v", chance, err)
	}
	if _, err := svc.AuroraChanceNow(ctx, 50, 10, values, aurora.Low); !errors.Is(err, ErrOutOfCoverage) {
		t.Errorf("outside Finland: err = %v", err)
	}

	storm := []aurora.RValue{
		{Station: "HAN", Time: now.Add(-4 * time.Minute), R: 5000},
		{Station: "TAR", Time: now.Add(-4 * time.Minute), R: 5000},
	}
	chance, err := svc.AuroraChanceNow(ctx, testLat, testLon, storm, aurora.Low)
	if err != nil {
		t.Fatal(err)
	}
	sky := aurora.Sky{SunElevation: aurora.SolarElevation(now, testLat, testLon)}
	if clear := sky.Chance(aurora.VeryHigh); chance > clear {
		t.Errorf("storm: chance %v under a sky that allows at most %v", chance, clear)
	}
}
