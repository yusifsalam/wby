package api

import (
	"context"
	"encoding/json"
	"math"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"wby/internal/aurora"
	"wby/internal/weather"
)

type auroraServiceStub struct {
	weatherServiceStub
	resp *weather.AuroraResponse
	err  error
}

func (s auroraServiceStub) GetAurora(ctx context.Context, lat, lon float64) (*weather.AuroraResponse, error) {
	return s.resp, s.err
}

func TestGetAurora(t *testing.T) {
	at := time.Date(2026, 12, 5, 20, 0, 0, 0, time.UTC)
	han, _ := aurora.StationByCode("HAN")
	cloud := 72.4
	best := at.Add(2 * time.Hour)
	h := NewHandler(auroraServiceStub{resp: &weather.AuroraResponse{
		GeomagneticLatitude: 57.84,
		KpThreshold:         5,
		Timezone:            "Europe/Helsinki",
		Now: &weather.AuroraNow{
			Time: at, Activity: aurora.Medium, Chance: aurora.Low,
			Sky:      aurora.Sky{SunElevation: -40.04, CloudCover: &cloud},
			Stations: []weather.AuroraStationR{{Station: han, R: 70.26, Time: at}},
		},
		Nights: []weather.AuroraNight{{
			Date: time.Date(2026, 12, 5, 0, 0, 0, 0, time.UTC), DarkHours: 15, Activity: aurora.Low, Chance: aurora.Low, BestHour: &best,
			Hours: []weather.AuroraHour{{Time: best, Kp: 6, Predicted: true, Activity: aurora.Low, Chance: aurora.Low, Sky: aurora.Sky{SunElevation: -50}}},
		}},
		History: &weather.AuroraHistory{Station: han, Values: []weather.TimeValue{{Time: at, Value: 70.26}}},
	}})

	rr := httptest.NewRecorder()
	h.getAurora(rr, httptest.NewRequest(http.MethodGet, "/v1/aurora?lat=60.17&lon=24.94", nil))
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
	now := resp["now"].(map[string]any)
	if now["activity"] != "medium" || now["chance"] != "low" {
		t.Errorf("now = %v", now)
	}
	sky := now["sky"].(map[string]any)
	if sky["sun_elevation"] != -40.0 || sky["cloud_cover"] != 72.0 {
		t.Errorf("sky = %v", sky)
	}
	station := now["stations"].([]any)[0].(map[string]any)
	if station["code"] != "HAN" || station["r"] != 70.3 || station["upper_threshold"] != 140.0 {
		t.Errorf("station = %v", station)
	}
	if resp["next_hour"] != nil {
		t.Errorf("next_hour = %v, want null", resp["next_hour"])
	}
	night := resp["nights"].([]any)[0].(map[string]any)
	if night["date"] != "2026-12-05" || night["best_hour"] != "2026-12-05T22:00:00Z" || night["dark_hours"] != 15.0 {
		t.Errorf("night = %v", night)
	}
	hour := night["hours"].([]any)[0].(map[string]any)
	if hour["sky"].(map[string]any)["cloud_cover"] != nil || hour["kp"] != 6.0 {
		t.Errorf("hour = %v", hour)
	}
	if hist := resp["history"].(map[string]any); hist["station"].(map[string]any)["code"] != "HAN" || len(hist["values"].([]any)) != 1 {
		t.Errorf("history = %v", hist)
	}
}

func TestGetAuroraUnavailable(t *testing.T) {
	for _, err := range []error{weather.ErrAuroraDisabled, weather.ErrOutOfCoverage} {
		rr := httptest.NewRecorder()
		NewHandler(auroraServiceStub{err: err}).getAurora(rr, httptest.NewRequest(http.MethodGet, "/v1/aurora?lat=60.17&lon=24.94", nil))
		if rr.Code != http.StatusNotFound {
			t.Errorf("%v: status = %d, want 404", err, rr.Code)
		}
	}
}

type auroraMapServiceStub struct {
	weatherServiceStub
	resp *weather.AuroraMap
	err  error
}

func (s auroraMapServiceStub) GetAuroraMap(ctx context.Context) (*weather.AuroraMap, error) {
	return s.resp, s.err
}

func TestGetAuroraMap(t *testing.T) {
	observed := time.Date(2026, 12, 5, 20, 0, 0, 0, time.UTC)
	h := NewHandler(auroraMapServiceStub{resp: &weather.AuroraMap{
		ObservedAt: observed,
		ForecastAt: observed.Add(30 * time.Minute),
		Max:        42.04,
		Grid: &weather.FieldGrid{
			Rows: 1, Cols: 2, MinLat: 60, MaxLat: 60, MinLon: 24, MaxLon: 24.1,
			Values: []float32{42.04, float32(math.NaN())},
		},
	}})

	rr := httptest.NewRecorder()
	h.getAuroraMap(rr, httptest.NewRequest(http.MethodGet, "/v1/map/aurora", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rr.Code, rr.Body)
	}
	var resp struct {
		DataTime   time.Time `json:"data_time"`
		ObservedAt time.Time `json:"observed_at"`
		Max        float64   `json:"max"`
		Grid       struct {
			Rows   int        `json:"rows"`
			Values []*float64 `json:"values"`
		} `json:"grid"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if !resp.DataTime.Equal(observed.Add(30*time.Minute)) || !resp.ObservedAt.Equal(observed) || resp.Max != 42 {
		t.Errorf("resp = %+v", resp)
	}
	if len(resp.Grid.Values) != 2 || resp.Grid.Values[0] == nil || *resp.Grid.Values[0] != 42 || resp.Grid.Values[1] != nil {
		t.Errorf("values = %v", resp.Grid.Values)
	}
}

func TestGetAuroraMapUnavailable(t *testing.T) {
	for err, want := range map[error]int{
		weather.ErrAuroraDisabled: http.StatusNotFound,
		weather.ErrAuroraMapStale: http.StatusServiceUnavailable,
	} {
		rr := httptest.NewRecorder()
		NewHandler(auroraMapServiceStub{err: err}).getAuroraMap(rr, httptest.NewRequest(http.MethodGet, "/v1/map/aurora", nil))
		if rr.Code != want {
			t.Errorf("%v: status = %d, want %d", err, rr.Code, want)
		}
	}
}
