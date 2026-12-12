package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"wby/internal/airquality"
	"wby/internal/weather"
)

type airQualityServiceStub struct {
	weatherServiceStub
	resp *weather.AirQualityResponse
	err  error
}

func (s airQualityServiceStub) GetAirQuality(ctx context.Context, lat, lon float64) (*weather.AirQualityResponse, error) {
	return s.resp, s.err
}

func TestGetAirQuality(t *testing.T) {
	f := func(v float64) *float64 { return &v }
	observed := time.Date(2026, 12, 6, 14, 0, 0, 0, time.UTC)
	fetched := time.Date(2026, 12, 6, 15, 2, 0, 0, time.UTC)
	hour := weather.AirQualityReading{
		Time: time.Date(2026, 12, 6, 15, 0, 0, 0, time.UTC), Index: airquality.Good, Dominant: airquality.PM25,
		Concentrations: airquality.Concentrations{PM25: f(1.46), O3: f(58.94)},
	}
	h := NewHandler(airQualityServiceStub{resp: &weather.AirQualityResponse{
		Timezone: "Europe/Helsinki",
		Current: weather.AirQualityReading{
			Time: observed, Index: airquality.Satisfactory, Dominant: airquality.O3,
			Concentrations: airquality.Concentrations{PM25: f(3), O3: f(61.1)},
		},
		Station: &airquality.NearStation{
			Station:    airquality.Station{FMISID: 100662, Name: "Helsinki Kallio 2"},
			DistanceKm: 1.44,
		},
		ForecastFetchedAt: fetched,
		Hourly:            []weather.AirQualityReading{hour},
		Days:              []weather.AirQualityDay{{Date: time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC), Index: airquality.Fair, Dominant: airquality.PM10}},
	}})

	rec := httptest.NewRecorder()
	h.getAirQuality(rec, httptest.NewRequest(http.MethodGet, "/v1/air-quality?lat=60.19&lon=24.95", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if got := rec.Header().Get("Cache-Control"); got != "public, max-age=600" {
		t.Errorf("Cache-Control = %q", got)
	}

	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	current := body["current"].(map[string]any)
	if current["source"] != "station" || current["index"] != 2.0 || current["level"] != "satisfactory" ||
		current["dominant"] != "o3" || current["observed_at"] != "2026-12-06T14:00:00Z" {
		t.Errorf("current = %v", current)
	}
	station := current["station"].(map[string]any)
	if station["fmisid"] != 100662.0 || station["name"] != "Helsinki Kallio 2" || station["distance_km"] != 1.4 {
		t.Errorf("station = %v", station)
	}
	pollutants := current["pollutants"].(map[string]any)
	if len(pollutants) != 2 || pollutants["pm25"] != 3.0 || pollutants["o3"] != 61.1 {
		t.Errorf("pollutants = %v, want only the measured ones", pollutants)
	}
	if body["timezone"] != "Europe/Helsinki" || body["forecast_fetched_at"] != "2026-12-06T15:02:00Z" {
		t.Errorf("timezone %v, fetched %v", body["timezone"], body["forecast_fetched_at"])
	}
	hourly := body["hourly"].([]any)[0].(map[string]any)
	if hourly["time"] != "2026-12-06T15:00:00Z" || hourly["index"] != 1.0 || hourly["level"] != "good" ||
		hourly["pm25"] != 1.5 || hourly["o3"] != 58.9 {
		t.Errorf("hourly = %v", hourly)
	}
	if _, ok := hourly["no2"]; ok {
		t.Errorf("hourly carries an unmeasured pollutant: %v", hourly)
	}
	day := body["days"].([]any)[0].(map[string]any)
	if day["date"] != "2026-12-06" || day["index"] != 3.0 || day["level"] != "fair" || day["dominant"] != "pm10" {
		t.Errorf("day = %v", day)
	}
}

func TestGetAirQualityFromModel(t *testing.T) {
	h := NewHandler(airQualityServiceStub{resp: &weather.AirQualityResponse{
		Timezone: "Europe/Helsinki",
		Current:  weather.AirQualityReading{Time: time.Date(2026, 12, 6, 15, 0, 0, 0, time.UTC), Index: airquality.Good},
	}})
	rec := httptest.NewRecorder()
	h.getAirQuality(rec, httptest.NewRequest(http.MethodGet, "/v1/air-quality?lat=68.9&lon=27", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d", rec.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	current := body["current"].(map[string]any)
	if current["source"] != "model" {
		t.Errorf("source = %v", current["source"])
	}
	for _, key := range []string{"station", "dominant"} {
		if _, ok := current[key]; ok {
			t.Errorf("current carries %q: %v", key, current)
		}
	}
	if body["forecast_fetched_at"] != nil {
		t.Errorf("forecast_fetched_at = %v, want null", body["forecast_fetched_at"])
	}
	if hourly, ok := body["hourly"].([]any); !ok || len(hourly) != 0 {
		t.Errorf("hourly = %v, want an empty list", body["hourly"])
	}
	if days, ok := body["days"].([]any); !ok || len(days) != 0 {
		t.Errorf("days = %v, want an empty list", body["days"])
	}
}

func TestGetAirQualityErrors(t *testing.T) {
	tests := []struct {
		name   string
		url    string
		err    error
		status int
	}{
		{"missing coordinates", "/v1/air-quality", nil, http.StatusBadRequest},
		{"outside Finland", "/v1/air-quality?lat=48.85&lon=2.35", weather.ErrOutOfCoverage, http.StatusNotFound},
		{"disabled", "/v1/air-quality?lat=60.17&lon=24.94", weather.ErrAirQualityDisabled, http.StatusNotFound},
		{"no data", "/v1/air-quality?lat=60.17&lon=24.94", weather.ErrAirQualityUnavailable, http.StatusServiceUnavailable},
		{"store failure", "/v1/air-quality?lat=60.17&lon=24.94", errors.New("database down"), http.StatusInternalServerError},
		{"deadline", "/v1/air-quality?lat=60.17&lon=24.94", context.DeadlineExceeded, http.StatusGatewayTimeout},
	}
	for _, tt := range tests {
		h := NewHandler(airQualityServiceStub{err: tt.err})
		rec := httptest.NewRecorder()
		h.getAirQuality(rec, httptest.NewRequest(http.MethodGet, tt.url, nil))
		if rec.Code != tt.status {
			t.Errorf("%s: status = %d, want %d", tt.name, rec.Code, tt.status)
		}
	}
}

type airQualityMapServiceStub struct {
	weatherServiceStub
	resp *weather.AirQualityMap
	err  error
	at   *time.Time
}

func (s airQualityMapServiceStub) GetAirQualityMap(ctx context.Context, at time.Time) (*weather.AirQualityMap, error) {
	if s.at != nil {
		*s.at = at
	}
	return s.resp, s.err
}

func TestGetAirQualityMap(t *testing.T) {
	hour := time.Date(2026, 12, 12, 9, 0, 0, 0, time.UTC)
	var asked time.Time
	h := NewHandler(airQualityMapServiceStub{at: &asked, resp: &weather.AirQualityMap{
		Time:   hour,
		Origin: time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC),
		Grid: &weather.FieldGrid{
			Rows: 1, Cols: 2, MinLat: 60, MaxLat: 60, MinLon: 24, MaxLon: 24.1,
			Values: []float32{1.405, 2.995},
		},
		Stations: []airquality.Reading{{
			Station:     airquality.Station{FMISID: 100662, Name: "Helsinki Kallio 2", Lat: 60.187, Lon: 24.951},
			Observation: airquality.Observation{Time: hour, Index: airquality.Fair},
		}},
	}})

	rec := httptest.NewRecorder()
	h.getAirQualityMap(rec, httptest.NewRequest(http.MethodGet, "/v1/map/air-quality?time=2026-12-12T09:00:00Z", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if !asked.Equal(hour) {
		t.Errorf("service asked for %v, want %v", asked, hour)
	}
	if got := rec.Header().Get("Cache-Control"); got != "public, max-age=600" {
		t.Errorf("Cache-Control = %q", got)
	}
	var body struct {
		DataTime    time.Time `json:"data_time"`
		ForecastRun time.Time `json:"forecast_run"`
		Grid        struct {
			Rows   int        `json:"rows"`
			Values []*float64 `json:"values"`
		} `json:"grid"`
		Stations []map[string]any `json:"stations"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if !body.DataTime.Equal(hour) || body.ForecastRun.Hour() != 0 || body.Grid.Rows != 1 {
		t.Errorf("body = %+v", body)
	}
	if len(body.Grid.Values) != 2 || *body.Grid.Values[1] != 2.995 {
		t.Errorf("grid values = %v", body.Grid.Values)
	}
	if len(body.Stations) != 1 || body.Stations[0]["level"] != "fair" || body.Stations[0]["index"] != 3.0 {
		t.Errorf("stations = %v", body.Stations)
	}

	rec = httptest.NewRecorder()
	h.getAirQualityMap(rec, httptest.NewRequest(http.MethodGet, "/v1/map/air-quality", nil))
	if !asked.IsZero() || rec.Header().Get("Cache-Control") != "public, max-age=300" {
		t.Errorf("without a time: asked %v, Cache-Control %q", asked, rec.Header().Get("Cache-Control"))
	}
}

func TestGetAirQualityMapErrors(t *testing.T) {
	tests := []struct {
		name   string
		url    string
		err    error
		status int
	}{
		{"bad time", "/v1/map/air-quality?time=noon", nil, http.StatusBadRequest},
		{"disabled", "/v1/map/air-quality", weather.ErrAirQualityDisabled, http.StatusNotFound},
		{"hour not covered", "/v1/map/air-quality?time=2027-01-01T00:00:00Z", weather.ErrAirQualityMapUnavailable, http.StatusNotFound},
		{"store failure", "/v1/map/air-quality", errors.New("database down"), http.StatusInternalServerError},
	}
	for _, tt := range tests {
		h := NewHandler(airQualityMapServiceStub{err: tt.err})
		rec := httptest.NewRecorder()
		h.getAirQualityMap(rec, httptest.NewRequest(http.MethodGet, tt.url, nil))
		if rec.Code != tt.status {
			t.Errorf("%s: status = %d, want %d", tt.name, rec.Code, tt.status)
		}
	}
}
