package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"wby/internal/weather"
)

type nowcastServiceStub struct {
	weatherServiceStub
	point *weather.PrecipitationNowcastPoint
	err   error
}

func (s nowcastServiceStub) GetPrecipitationNowcastPoint(ctx context.Context, lat, lon float64) (*weather.PrecipitationNowcastPoint, error) {
	return s.point, s.err
}

func TestGetPrecipitationNowcast(t *testing.T) {
	origin := time.Date(2026, 12, 5, 10, 0, 0, 0, time.UTC)
	rate := 1.25
	h := NewHandler(nowcastServiceStub{point: &weather.PrecipitationNowcastPoint{
		Origin: origin,
		Steps: []weather.NowcastStep{
			{Time: origin, Rate: &rate},
			{Time: origin.Add(5 * time.Minute)},
		},
	}})

	rr := httptest.NewRecorder()
	h.getPrecipitationNowcast(rr, httptest.NewRequest(http.MethodGet, "/v1/precipitation/nowcast?lat=60.17&lon=24.94", nil))

	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rr.Code, rr.Body)
	}
	if got := rr.Header().Get("Cache-Control"); got != "public, max-age=60" {
		t.Fatalf("Cache-Control = %q", got)
	}
	var resp struct {
		Origin   time.Time `json:"origin"`
		Coverage bool      `json:"coverage"`
		Steps    []struct {
			Time time.Time `json:"time"`
			Rate *float64  `json:"rate"`
		} `json:"steps"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode: %v", err)
	}
	if !resp.Origin.Equal(origin) || !resp.Coverage || len(resp.Steps) != 2 {
		t.Fatalf("unexpected response: %+v", resp)
	}
	if resp.Steps[0].Rate == nil || *resp.Steps[0].Rate != 1.25 || resp.Steps[1].Rate != nil {
		t.Fatalf("unexpected rates: %+v", resp.Steps)
	}
}

func TestGetPrecipitationNowcastUnavailable(t *testing.T) {
	h := NewHandler(nowcastServiceStub{err: weather.ErrPrecipitationDisabled})
	rr := httptest.NewRecorder()
	h.getPrecipitationNowcast(rr, httptest.NewRequest(http.MethodGet, "/v1/precipitation/nowcast?lat=60.17&lon=24.94", nil))
	if rr.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rr.Code)
	}
}
