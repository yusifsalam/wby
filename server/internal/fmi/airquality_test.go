package fmi

import (
	"os"
	"testing"
	"time"

	"wby/internal/airquality"
)

func TestParseAirQualityObservations(t *testing.T) {
	data, err := os.ReadFile("testdata/airquality_observations.xml")
	if err != nil {
		t.Fatal(err)
	}
	stations, err := ParseAirQualityObservations(data)
	if err != nil {
		t.Fatal(err)
	}
	if len(stations) != 2 {
		t.Fatalf("got %d stations, want 2", len(stations))
	}

	kallio := stations[0]
	if kallio.Station.FMISID != 100662 || kallio.Station.Name != "Helsinki Kallio 2" ||
		kallio.Station.Lat != 60.18739 || kallio.Station.Lon != 24.9506 {
		t.Errorf("station = %+v", kallio.Station)
	}
	if len(kallio.Observations) != 4 {
		t.Fatalf("got %d hours, want 4", len(kallio.Observations))
	}
	first, last := kallio.Observations[0], kallio.Observations[3]
	if !first.Time.Equal(time.Date(2026, 12, 6, 11, 0, 0, 0, time.UTC)) || first.Index != airquality.Good {
		t.Errorf("first hour = %v index %d", first.Time, first.Index)
	}
	if !last.Time.Equal(time.Date(2026, 12, 6, 14, 0, 0, 0, time.UTC)) || last.Index != airquality.Satisfactory {
		t.Errorf("last hour = %v index %d", last.Time, last.Index)
	}
	wantLast := map[string]float64{"pm25": 3.0, "pm10": 5.8, "no2": 7.4, "o3": 61.1, "so2": 0.5}
	gotLast := map[string]*float64{"pm25": last.PM25, "pm10": last.PM10, "no2": last.NO2, "o3": last.O3, "so2": last.SO2}
	for name, want := range wantLast {
		if got := gotLast[name]; got == nil || *got != want {
			t.Errorf("%s = %v, want %v", name, got, want)
		}
	}

	street := stations[1]
	if street.Station.FMISID != 100742 || len(street.Observations) != 4 {
		t.Fatalf("second station = %+v with %d hours", street.Station, len(street.Observations))
	}
	hour := street.Observations[3]
	if hour.Index != airquality.Good || hour.PM10 == nil || *hour.PM10 != 8.0 {
		t.Errorf("street hour = %+v", hour)
	}
	if hour.O3 != nil || hour.SO2 != nil {
		t.Errorf("NaN values kept: o3 %v so2 %v", hour.O3, hour.SO2)
	}
}

func TestParseAirQualityForecast(t *testing.T) {
	data, err := os.ReadFile("testdata/airquality_forecast.xml")
	if err != nil {
		t.Fatal(err)
	}
	hours, err := ParseAirQualityForecast(data)
	if err != nil {
		t.Fatal(err)
	}
	if len(hours) != 3 {
		t.Fatalf("got %d hours, want the 3 the run covers", len(hours))
	}
	first := hours[0]
	if !first.Time.Equal(time.Date(2026, 12, 10, 21, 0, 0, 0, time.UTC)) {
		t.Errorf("first hour = %v", first.Time)
	}
	want := map[string]float64{"pm25": 0.7, "pm10": 3.1, "no2": 4.2, "o3": 69.8, "so2": 0.9}
	got := map[string]*float64{"pm25": first.PM25, "pm10": first.PM10, "no2": first.NO2, "o3": first.O3, "so2": first.SO2}
	for name, w := range want {
		if g := got[name]; g == nil || *g != w {
			t.Errorf("%s = %v, want %v", name, g, w)
		}
	}
	if level, dominant := first.Index(); level != airquality.Satisfactory || dominant != airquality.O3 {
		t.Errorf("index = %d %q, want 2 o3", level, dominant)
	}
	if !hours[2].Time.Equal(time.Date(2026, 12, 10, 23, 0, 0, 0, time.UTC)) {
		t.Errorf("last hour = %v", hours[2].Time)
	}
}

func TestParseAirQualityRejectsBrokenXML(t *testing.T) {
	if _, err := ParseAirQualityObservations([]byte("<wfs:FeatureCollection")); err == nil {
		t.Error("observations: no error for broken XML")
	}
	if _, err := ParseAirQualityForecast([]byte("<wfs:FeatureCollection")); err == nil {
		t.Error("forecast: no error for broken XML")
	}
}
