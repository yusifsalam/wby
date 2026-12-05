package fmi

import (
	"bytes"
	"math"
	"os"
	"slices"
	"testing"
	"time"

	"wby/internal/weather"
)

func TestParseObservations(t *testing.T) {
	data, err := os.ReadFile("testdata/observations.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseObservations(data)
	if err != nil {
		t.Fatal(err)
	}

	if len(result.Stations) == 0 {
		t.Fatal("expected at least one station")
	}

	station := result.Stations[0]
	if station.Name == "" {
		t.Error("station name should not be empty")
	}
	if station.Lat == 0 || station.Lon == 0 {
		t.Errorf("station coordinates should not be zero: %f, %f", station.Lat, station.Lon)
	}

	if len(result.Observations) == 0 {
		t.Fatal("expected at least one observation")
	}

	// Observations are sorted by time, so last is latest
	obs := result.Observations[len(result.Observations)-1]
	if obs.Temperature == nil {
		t.Error("latest observation should have temperature")
	}
}

func TestParseObservationsNoSnowMarkerIsZero(t *testing.T) {
	data, err := os.ReadFile("testdata/observations.xml")
	if err != nil {
		t.Fatal(err)
	}
	series := bytes.Index(data, []byte(`gml:id="obs-obs-1-1-snow_aws"`))
	if series < 0 {
		t.Fatal("expected snow_aws series in fixture")
	}
	data = slices.Concat(data[:series], bytes.Replace(data[series:],
		[]byte("<wml2:value>25.0</wml2:value>"), []byte("<wml2:value>-1.0</wml2:value>"), 1))

	result, err := ParseObservations(data)
	if err != nil {
		t.Fatal(err)
	}

	at := time.Date(2026, 2, 15, 19, 50, 0, 0, time.UTC)
	for _, o := range result.Observations {
		if o.FMISID != 100971 || !o.ObservedAt.Equal(at) {
			continue
		}
		if o.SnowDepth == nil || *o.SnowDepth != 0 {
			t.Fatalf("SnowDepth = %v, want 0", o.SnowDepth)
		}
		return
	}
	t.Fatal("expected observation for FMISID 100971 at 19:50")
}

func TestCircularMeanDegreesPtrWrapAround(t *testing.T) {
	got := circularMeanDegreesPtr([]float64{350, 10})
	if got == nil {
		t.Fatal("expected mean direction")
	}
	if math.Abs(*got-0) > 1e-6 && math.Abs(*got-360) > 1e-6 {
		t.Fatalf("expected mean direction near north, got %f", *got)
	}
}

func TestCircularMeanDegreesPtrEmpty(t *testing.T) {
	if got := circularMeanDegreesPtr(nil); got != nil {
		t.Fatalf("expected nil for empty input, got %v", *got)
	}
}

func TestParseObservationsStationNamePreference(t *testing.T) {
	data, err := os.ReadFile("testdata/observations.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseObservations(data)
	if err != nil {
		t.Fatal(err)
	}

	var found bool
	for _, st := range result.Stations {
		if st.FMISID != 100971 {
			continue
		}
		found = true
		if st.Name != "Helsinki Kaisaniemi" {
			t.Fatalf("unexpected station name for FMISID 100971: %q", st.Name)
		}
		if st.WMOCode != "2978" {
			t.Fatalf("unexpected WMO code for FMISID 100971: %q", st.WMOCode)
		}
	}
	if !found {
		t.Fatal("expected station FMISID 100971 in fixture")
	}
}

func TestParseForecast(t *testing.T) {
	data, err := os.ReadFile("testdata/forecast.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseForecast(data, 60.17, 24.94)
	if err != nil {
		t.Fatal(err)
	}

	if result.Timezone != "Europe/Helsinki" {
		t.Fatalf("expected timezone Europe/Helsinki, got %q", result.Timezone)
	}

	if len(result.Forecasts) == 0 {
		t.Fatal("expected at least one daily forecast")
	}

	day := result.Forecasts[0]
	if day.TempHigh == nil {
		t.Error("expected temp_high to be set")
	}
	if day.TempLow == nil {
		t.Error("expected temp_low to be set")
	}
	if day.Date.IsZero() {
		t.Error("expected date to be set")
	}
	if day.WindSpeed == nil {
		t.Error("expected wind_speed_avg to be set")
	}
	if day.WindDir == nil {
		t.Error("expected wind_direction_avg to be set")
	}
	if day.HumidityAvg == nil {
		t.Error("expected humidity_avg to be set")
	}
	// The fixture's SmartSymbol series is 7 by day and 107 at night; the daily
	// symbol must be a day code.
	if day.Symbol == nil || *day.Symbol != "7" {
		t.Errorf("expected daily symbol 7, got %v", day.Symbol)
	}

	hourly, err := ParseHourlyForecast(data, 0)
	if err != nil {
		t.Fatal(err)
	}
	loc, err := time.LoadLocation(result.Timezone)
	if err != nil {
		t.Fatal(err)
	}
	var feels []float64
	for _, h := range hourly {
		if h.FeelsLike != nil && h.Time.In(loc).Format("2006-01-02") == day.Date.Format("2006-01-02") {
			feels = append(feels, *h.FeelsLike)
		}
	}
	if len(feels) == 0 {
		t.Fatal("expected hourly feels_like on the first day")
	}
	if day.FeelsLikeHigh == nil || *day.FeelsLikeHigh != slices.Max(feels) {
		t.Errorf("expected feels_like_high %v, got %v", slices.Max(feels), day.FeelsLikeHigh)
	}
	if day.FeelsLikeLow == nil || *day.FeelsLikeLow != slices.Min(feels) {
		t.Errorf("expected feels_like_low %v, got %v", slices.Min(feels), day.FeelsLikeLow)
	}
	if day.FeelsLikeAvg == nil || *day.FeelsLikeAvg < *day.FeelsLikeLow || *day.FeelsLikeAvg > *day.FeelsLikeHigh {
		t.Errorf("expected feels_like_avg within [low, high], got %v", day.FeelsLikeAvg)
	}
	if *day.FeelsLikeHigh == *day.TempHigh {
		t.Errorf("expected feels_like_high to differ from temp_high %v", *day.TempHigh)
	}

	for i := 1; i < len(result.Forecasts); i++ {
		if !result.Forecasts[i].Date.After(result.Forecasts[i-1].Date) {
			t.Fatalf("daily forecasts not sorted: %s after %s", result.Forecasts[i].Date, result.Forecasts[i-1].Date)
		}
	}
}

func TestRepresentativeSymbol(t *testing.T) {
	loc, err := time.LoadLocation("Europe/Helsinki")
	if err != nil {
		t.Fatal(err)
	}
	at := func(hourUTC int, val float64) hourlyEntry {
		return hourlyEntry{t: time.Date(2026, 2, 16, hourUTC, 0, 0, 0, time.UTC), val: val}
	}

	// Helsinki is UTC+2 in February, so daytime 07:00–18:59 local is 05:00–16:59 UTC.
	// A dry day: the most cloud cover wins, which here is 15:00 local.
	entries := []hourlyEntry{at(6, 101), at(12, 4), at(13, 7), at(14, 1), at(20, 107)}
	if got := representativeSymbol(entries, "2026-02-16", loc); got == nil || *got != "7" {
		t.Errorf("expected most severe daytime pick 7, got %v", got)
	}

	// Equal severity is broken by closeness to 15:00 local: 11:00 UTC is
	// 13:00 local (2h away) versus 16:00 UTC at 18:00 local (3h away).
	entries = []hourlyEntry{at(6, 101), at(11, 4), at(16, 4)}
	if got := representativeSymbol(entries, "2026-02-16", loc); got == nil || *got != "4" {
		t.Errorf("expected nearest-hour tie-break 4, got %v", got)
	}

	// A rainy morning before a clear afternoon warns about the rain, and a
	// thundershower beats moderate rain.
	entries = []hourlyEntry{at(5, 38), at(6, 74), at(7, 21), at(9, 1), at(13, 1), at(16, 2)}
	if got := representativeSymbol(entries, "2026-02-16", loc); got == nil || *got != "74" {
		t.Errorf("expected most severe daytime pick 74, got %v", got)
	}

	// Night-time precipitation does not override a dry daytime, but a night
	// code that falls inside the daytime window counts as its day variant.
	entries = []hourlyEntry{at(2, 139), at(5, 104), at(13, 1), at(20, 177)}
	if got := representativeSymbol(entries, "2026-02-16", loc); got == nil || *got != "4" {
		t.Errorf("expected daytime-only pick 4, got %v", got)
	}

	// With no daytime hours at all (the end of the forecast window), the hour
	// nearest 15:00 local wins regardless of severity.
	entries = []hourlyEntry{at(0, 138), at(3, 104)}
	if got := representativeSymbol(entries, "2026-02-16", loc); got == nil || *got != "4" {
		t.Errorf("expected nearest-hour fallback 4, got %v", got)
	}

	// Entries from other days are ignored.
	entries = []hourlyEntry{{t: time.Date(2026, 2, 17, 13, 0, 0, 0, time.UTC), val: 38}}
	if got := representativeSymbol(entries, "2026-02-16", loc); got != nil {
		t.Errorf("expected nil for a day without entries, got %q", *got)
	}
	if got := representativeSymbol(nil, "2026-02-16", loc); got != nil {
		t.Errorf("expected nil for no entries, got %q", *got)
	}
}

func TestParseHourlyForecast(t *testing.T) {
	data, err := os.ReadFile("testdata/forecast.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseHourlyForecast(data, 12)
	if err != nil {
		t.Fatal(err)
	}
	if len(result) == 0 {
		t.Fatal("expected hourly forecast entries")
	}
	if len(result) > 12 {
		t.Fatalf("expected at most 12 entries, got %d", len(result))
	}
	if result[0].Time.IsZero() {
		t.Fatal("expected first hourly time to be set")
	}
	if result[0].WindSpeed == nil {
		t.Error("expected hourly wind_speed to be set")
	}
	if result[0].WindDir == nil {
		t.Error("expected hourly wind_direction to be set")
	}
	if result[0].Humidity == nil {
		t.Error("expected hourly humidity to be set")
	}
	if result[0].Symbol == nil || *result[0].Symbol != "7" {
		t.Errorf("expected hourly SmartSymbol 7, got %v", result[0].Symbol)
	}
	if result[0].WindGust == nil {
		t.Error("expected hourly wind_gust to be set")
	}
	if result[0].Pressure == nil {
		t.Error("expected hourly pressure to be set")
	}
	if result[0].CloudCover == nil {
		t.Error("expected hourly cloud_cover to be set")
	}
	if result[0].LowCloud == nil || *result[0].LowCloud > *result[0].CloudCover {
		t.Errorf("expected hourly middle-and-low cloud at most the total, got %v / %v", result[0].LowCloud, result[0].CloudCover)
	}
	if result[0].PoP == nil {
		t.Error("expected hourly pop to be set")
	}
	if result[0].FeelsLike == nil || result[0].Temperature == nil || *result[0].FeelsLike >= *result[0].Temperature {
		t.Errorf("expected hourly feels_like below temperature, got %v / %v", result[0].FeelsLike, result[0].Temperature)
	}
	for i := 1; i < len(result); i++ {
		if result[i].Time.Before(result[i-1].Time) {
			t.Fatalf("hourly forecast not sorted: %s before %s", result[i].Time, result[i-1].Time)
		}
	}
}

func TestParseClimateNormals(t *testing.T) {
	data, err := os.ReadFile("testdata/climate_normals.xml")
	if err != nil {
		t.Fatal(err)
	}

	normals, err := ParseClimateNormals(data)
	if err != nil {
		t.Fatal(err)
	}

	if len(normals) == 0 {
		t.Fatal("expected at least one climate normal entry")
	}

	// Should have 12 months for the station
	byMonth := make(map[int]weather.ClimateNormal)
	for _, n := range normals {
		byMonth[n.Month] = n
	}
	if len(byMonth) != 12 {
		t.Fatalf("expected 12 months, got %d", len(byMonth))
	}

	// January should have sub-zero temp_avg for Helsinki
	jan, ok := byMonth[1]
	if !ok {
		t.Fatal("missing January")
	}
	if jan.TempAvg == nil {
		t.Fatal("January temp_avg should not be nil")
	}
	if *jan.TempAvg > 5 {
		t.Errorf("Helsinki January average should be below 5°C, got %f", *jan.TempAvg)
	}
	if jan.FMISID != 100971 {
		t.Errorf("expected FMISID 100971, got %d", jan.FMISID)
	}

	// July should have positive temp and precipitation
	jul := byMonth[7]
	if jul.TempAvg == nil || *jul.TempAvg < 10 {
		t.Errorf("Helsinki July average should be above 10°C, got %v", jul.TempAvg)
	}
	if jul.TempHigh == nil {
		t.Error("July temp_high should not be nil")
	}
	if jul.TempLow == nil {
		t.Error("July temp_low should not be nil")
	}
	if jul.PrecipMm == nil {
		t.Error("July precip_mm should not be nil")
	}
}

func TestParseForecastDefaultParamsFixture(t *testing.T) {
	data, err := os.ReadFile("testdata/forecast.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseForecast(data, 60.17, 24.94)
	if err != nil {
		t.Fatal(err)
	}
	if len(result.Forecasts) == 0 {
		t.Fatal("expected daily forecast entries")
	}

	day := result.Forecasts[0]
	if day.TempAvg == nil {
		t.Error("expected temperature_avg")
	}
	if day.PressureAvg == nil {
		t.Error("expected pressure_avg")
	}
	if day.DewPointAvg == nil {
		t.Error("expected dew_point_avg")
	}
	if day.TotalCloudCoverAvg == nil {
		t.Error("expected total_cloud_cover_avg")
	}
	if day.HourlyMaximumGustMax == nil {
		t.Error("expected hourly_maximum_gust_max")
	}
	if day.PoPAvg == nil || day.PoPMax == nil {
		t.Error("expected pop_avg and pop_max")
	} else if *day.PoPMax < *day.PoPAvg {
		t.Errorf("pop_max %v below pop_avg %v", *day.PoPMax, *day.PoPAvg)
	}
	if day.ProbabilityThunderstormAvg == nil {
		t.Error("expected probability_thunderstorm_avg")
	}
	if day.PotentialPrecipitationTypeMode == nil {
		t.Error("expected potential_precipitation_type_mode")
	}
	if day.PrecipitationTypeMode == nil {
		t.Error("expected precipitation_type_mode")
	}
	// RadiationGlobalAvg is omitted: the fixture was captured at night so all
	// radiation values are NaN, which the parser correctly maps to nil.
	if day.WeatherNumberMode == nil {
		t.Error("expected weather_number_mode")
	}
	if day.WindUMSAvg == nil {
		t.Error("expected wind_ums_avg")
	}
	if day.WindVMSAvg == nil {
		t.Error("expected wind_vms_avg")
	}
	if day.WindVectorMSAvg != nil {
		t.Errorf("wind_vector_ms_avg = %v, want nil: FMI packs speed and direction into one number, which cannot be averaged", *day.WindVectorMSAvg)
	}
}

func TestParseForecastDropsPartialTailDay(t *testing.T) {
	data, err := os.ReadFile("testdata/forecast.xml")
	if err != nil {
		t.Fatal(err)
	}

	result, err := ParseForecast(data, 60.17, 24.94)
	if err != nil {
		t.Fatal(err)
	}

	var dates []string
	for _, f := range result.Forecasts {
		dates = append(dates, f.Date.Format("2006-01-02"))
	}
	want := []string{"2026-02-16", "2026-02-17", "2026-02-18"}
	if !slices.Equal(dates, want) {
		t.Fatalf("dates = %v, want %v (the fixture ends 09:00 local on Feb 19)", dates, want)
	}
}

func TestParseObservationsSkipsStationsWithoutPosition(t *testing.T) {
	data, err := os.ReadFile("testdata/observations.xml")
	if err != nil {
		t.Fatal(err)
	}
	pos := []byte("<gml:pos>60.17523 24.94459 </gml:pos>")
	series := bytes.Count(data, pos)
	if series == 0 {
		t.Fatal("expected station positions in fixture")
	}

	result, err := ParseObservations(bytes.ReplaceAll(data, pos, []byte("<gml:pos></gml:pos>")))
	if err != nil {
		t.Fatal(err)
	}
	if len(result.Stations) != 0 || len(result.Observations) != 0 {
		t.Fatalf("got %d stations and %d observations, want none", len(result.Stations), len(result.Observations))
	}
	if result.SkippedMembers != series {
		t.Fatalf("SkippedMembers = %d, want %d", result.SkippedMembers, series)
	}

	result, err = ParseObservations(bytes.ReplaceAll(data,
		[]byte(`stationcode/fmisid">100971<`), []byte(`stationcode/fmisid">unknown<`)))
	if err != nil {
		t.Fatal(err)
	}
	if len(result.Stations) != 0 || result.SkippedMembers != series {
		t.Fatalf("unparseable FMISID: got %d stations, %d skipped; want 0 and %d", len(result.Stations), result.SkippedMembers, series)
	}
}

func TestParsePos(t *testing.T) {
	cases := []struct {
		in       string
		lat, lon float64
	}{
		{"60.17523 24.94459 ", 60.17523, 24.94459},
		{"", 0, 0},
		{"60.17523", 0, 0},
		{"60.17523 east", 0, 0},
		{"NaN 24.9", 0, 0},
		{"60.1 Inf", 0, 0},
	}
	for _, c := range cases {
		lat, lon := parsePos(c.in)
		if lat != c.lat || lon != c.lon {
			t.Errorf("parsePos(%q) = %v, %v; want %v, %v", c.in, lat, lon, c.lat, c.lon)
		}
	}
}

func TestForecastTimeWindowEndsOnLastHourOfLastDay(t *testing.T) {
	loc, err := time.LoadLocation(weather.DefaultPlaceTimezone)
	if err != nil {
		t.Fatal(err)
	}
	startRaw, endRaw := forecastTimeWindow(11)
	start, err := time.Parse(time.RFC3339, startRaw)
	if err != nil {
		t.Fatal(err)
	}
	end, err := time.Parse(time.RFC3339, endRaw)
	if err != nil {
		t.Fatal(err)
	}
	start, end = start.In(loc), end.In(loc)

	if start.Hour() != 0 || start.Minute() != 0 {
		t.Errorf("start = %s, want local midnight", start)
	}
	if end.Hour() != 23 {
		t.Errorf("end = %s, want 23:00 local", end)
	}
	if got, want := end.Format("2006-01-02"), start.AddDate(0, 0, 10).Format("2006-01-02"); got != want {
		t.Errorf("end date = %s, want %s (11 whole days)", got, want)
	}
}

func TestParseTimeValuesSkipsMissing(t *testing.T) {
	data, err := os.ReadFile("testdata/visibility_forecast.xml")
	if err != nil {
		t.Fatal(err)
	}

	values, err := ParseTimeValues(data, "visibility")
	if err != nil {
		t.Fatal(err)
	}
	if len(values) != 4 {
		t.Fatalf("got %d values, want 4 (NaN hours skipped)", len(values))
	}
	first := time.Date(2026, 11, 28, 6, 0, 0, 0, time.UTC)
	if !values[0].Time.Equal(first) || values[0].Value != 17294.4 {
		t.Errorf("first = %v %v, want %v 17294.4", values[0].Time, values[0].Value, first)
	}

	other, err := ParseTimeValues(data, "temperature")
	if err != nil {
		t.Fatal(err)
	}
	if len(other) != 0 {
		t.Errorf("got %d values for an absent parameter, want 0", len(other))
	}
}
