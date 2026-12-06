package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"wby/internal/warnings"
	"wby/internal/weather"
)

type warningsServiceStub struct {
	weatherServiceStub
	place *weather.WarningsResponse
	all   *weather.WarningsMap
	err   error
}

func (s warningsServiceStub) GetWarnings(ctx context.Context, lat, lon float64) (*weather.WarningsResponse, error) {
	return s.place, s.err
}

func (s warningsServiceStub) GetWarningsMap(ctx context.Context) (*weather.WarningsMap, error) {
	return s.all, s.err
}

func testWarning() warnings.Alert {
	helsinki := time.FixedZone("EET", 2*3600)
	probability, speed := 20.0, 14.0
	return warnings.Alert{
		ID: "urn:oid:2", RootID: "urn:oid:1", Event: "trafficWeather", Severity: warnings.Orange,
		Sent:    time.Date(2026, 12, 6, 11, 32, 30, 0, helsinki),
		Onset:   time.Date(2026, 12, 7, 23, 0, 0, 0, helsinki),
		Expires: time.Date(2026, 12, 9, 0, 0, 0, 0, helsinki),
		Parameters: warnings.Parameters{
			Probability: &probability, WindSpeed: &speed, Causes: []string{"snow", "freezingRain"},
		},
		Texts: map[string]warnings.Text{
			warnings.English: {Event: "Traffic weather warning", Headline: "Orange traffic weather warning", Description: "Bad road conditions.", Impacts: "Driving is difficult."},
			warnings.Finnish: {Event: "Liikennesää", Headline: "Oranssi liikennesää", Description: "Huono ajokeli."},
		},
		Areas: []warnings.Area{{
			Names:    map[string]string{warnings.English: "Kainuu", warnings.Swedish: "Kajanaland"},
			Polygons: [][]float64{{64, 27, 64, 28, 65, 28, 64, 27}},
		}},
	}
}

func TestGetWarnings(t *testing.T) {
	alert := testWarning()
	updated := time.Date(2026, 12, 6, 9, 32, 30, 0, time.UTC)
	h := NewHandler(warningsServiceStub{place: &weather.WarningsResponse{
		UpdatedAt: updated,
		Timezone:  "Europe/Helsinki",
		Warnings:  []warnings.PlaceWarning{{Alert: alert, AreaNames: alert.Areas[0].Names}},
	}})

	rr := httptest.NewRecorder()
	h.getWarnings(rr, httptest.NewRequest(http.MethodGet, "/v1/warnings?lat=64.2&lon=27.7", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rr.Code, rr.Body)
	}
	if got := rr.Header().Get("Cache-Control"); got != "public, max-age=120" {
		t.Errorf("Cache-Control = %q", got)
	}
	var resp map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if resp["updated_at"] != "2026-12-06T09:32:30Z" || resp["timezone"] != "Europe/Helsinki" {
		t.Errorf("response = %v", resp)
	}
	w := resp["warnings"].([]any)[0].(map[string]any)
	want := map[string]any{
		"id": "urn:oid:1", "event": "traffic_weather", "severity": "orange", "marine": false,
		"title": "Traffic weather warning", "headline": "Orange traffic weather warning",
		"description": "Bad road conditions.", "impacts": "Driving is difficult.", "area": "Kainuu",
		"onset": "2026-12-07T21:00:00Z", "expires": "2026-12-08T22:00:00Z", "issued_at": "2026-12-06T09:32:30Z",
		"probability": 20.0, "wind_speed": 14.0, "wind_direction": nil, "precipitation": nil,
		"precipitation_period": nil, "temperature": nil, "wave_height": nil, "uv_index": nil,
	}
	for key, value := range want {
		got, present := w[key]
		if !present || got != value {
			t.Errorf("%s = %v (present %v), want %v", key, got, present, value)
		}
	}
	if causes := w["causes"].([]any); len(causes) != 2 || causes[0] != "snow" || causes[1] != "freezing_rain" {
		t.Errorf("causes = %v", causes)
	}
	if _, present := w["areas"]; present {
		t.Error("the place response should not carry polygons")
	}

	rr = httptest.NewRecorder()
	h.getWarnings(rr, httptest.NewRequest(http.MethodGet, "/v1/warnings?lat=64.2&lon=27.7&lang=fi", nil))
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	w = resp["warnings"].([]any)[0].(map[string]any)
	if w["title"] != "Liikennesää" || w["impacts"] != nil || w["area"] != "Kainuu" {
		t.Errorf("finnish warning = %v", w)
	}
}

func TestGetWarningsEmpty(t *testing.T) {
	h := NewHandler(warningsServiceStub{place: &weather.WarningsResponse{Timezone: "Europe/Helsinki"}})
	rr := httptest.NewRecorder()
	h.getWarnings(rr, httptest.NewRequest(http.MethodGet, "/v1/warnings?lat=60.17&lon=24.94", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d", rr.Code)
	}
	if got := rr.Body.String(); got != `{"updated_at":null,"timezone":"Europe/Helsinki","warnings":[]}`+"\n" {
		t.Errorf("body = %s", got)
	}
}

func TestGetWarningsRejectsBadRequests(t *testing.T) {
	h := NewHandler(warningsServiceStub{place: &weather.WarningsResponse{}, all: &weather.WarningsMap{}})
	for _, path := range []string{"/v1/warnings?lat=60.17", "/v1/warnings?lat=60.17&lon=24.94&lang=de"} {
		rr := httptest.NewRecorder()
		h.getWarnings(rr, httptest.NewRequest(http.MethodGet, path, nil))
		if rr.Code != http.StatusBadRequest {
			t.Errorf("%s: status = %d, want 400", path, rr.Code)
		}
	}
	rr := httptest.NewRecorder()
	h.getWarningsMap(rr, httptest.NewRequest(http.MethodGet, "/v1/map/warnings?lang=de", nil))
	if rr.Code != http.StatusBadRequest {
		t.Errorf("map: status = %d, want 400", rr.Code)
	}
}

func TestGetWarningsUnavailable(t *testing.T) {
	for _, err := range []error{weather.ErrWarningsDisabled, weather.ErrOutOfCoverage} {
		rr := httptest.NewRecorder()
		NewHandler(warningsServiceStub{err: err}).getWarnings(rr, httptest.NewRequest(http.MethodGet, "/v1/warnings?lat=60.17&lon=24.94", nil))
		if rr.Code != http.StatusNotFound {
			t.Errorf("%v: status = %d, want 404", err, rr.Code)
		}
	}
	rr := httptest.NewRecorder()
	NewHandler(warningsServiceStub{err: weather.ErrWarningsDisabled}).getWarningsMap(rr, httptest.NewRequest(http.MethodGet, "/v1/map/warnings", nil))
	if rr.Code != http.StatusNotFound {
		t.Errorf("map: status = %d, want 404", rr.Code)
	}
}

func TestGetWarningsMap(t *testing.T) {
	h := NewHandler(warningsServiceStub{all: &weather.WarningsMap{
		Timezone: "Europe/Helsinki",
		Warnings: []warnings.Alert{testWarning()},
	}})
	rr := httptest.NewRecorder()
	h.getWarningsMap(rr, httptest.NewRequest(http.MethodGet, "/v1/map/warnings?lang=sv", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rr.Code, rr.Body)
	}
	var resp struct {
		Warnings []struct {
			ID    string `json:"id"`
			Title string `json:"title"`
			Area  string `json:"area"`
			Areas []struct {
				Name     string      `json:"name"`
				Polygons [][]float64 `json:"polygons"`
			} `json:"areas"`
		} `json:"warnings"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if len(resp.Warnings) != 1 || resp.Warnings[0].ID != "urn:oid:1" || resp.Warnings[0].Title != "Traffic weather warning" ||
		resp.Warnings[0].Area != "Kajanaland" {
		t.Fatalf("warnings = %+v", resp.Warnings)
	}
	area := resp.Warnings[0].Areas[0]
	if area.Name != "Kajanaland" || len(area.Polygons) != 1 || len(area.Polygons[0]) != 8 || area.Polygons[0][1] != 27 {
		t.Errorf("area = %+v", area)
	}
}
