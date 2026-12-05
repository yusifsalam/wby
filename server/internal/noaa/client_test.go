package noaa

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func fixtureServer(t *testing.T) *httptest.Server {
	t.Helper()
	files := map[string]string{
		"/json/ovation_aurora_latest.json":               "testdata/ovation.json",
		"/products/noaa-planetary-k-index-forecast.json": "testdata/kp.json",
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path, ok := files[r.URL.Path]
		if !ok {
			http.NotFound(w, r)
			return
		}
		data, err := os.ReadFile(path)
		if err != nil {
			t.Error(err)
		}
		w.Write(data)
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestFetchOvation(t *testing.T) {
	g, err := NewClient(fixtureServer(t).URL).FetchOvation(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if !g.ObservedAt.Equal(time.Date(2026, 12, 5, 14, 23, 0, 0, time.UTC)) || !g.ForecastAt.Equal(time.Date(2026, 12, 5, 15, 25, 0, 0, time.UTC)) {
		t.Errorf("times = %v, %v", g.ObservedAt, g.ForecastAt)
	}
	for _, tc := range []struct{ lat, lon, want float64 }{{65, 25, 3}, {69, 25, 8}, {67, 25, 5}} {
		if v, ok := g.Value(tc.lat, tc.lon); !ok || v != tc.want {
			t.Errorf("Value(%v, %v) = %v, %v; want %v", tc.lat, tc.lon, v, ok, tc.want)
		}
	}
}

func TestFetchKpForecast(t *testing.T) {
	periods, err := NewClient(fixtureServer(t).URL).FetchKpForecast(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if len(periods) != 24 {
		t.Fatalf("got %d periods, want 24", len(periods))
	}
	first, last := periods[0], periods[len(periods)-1]
	if !first.Start.Equal(time.Date(2026, 12, 5, 3, 0, 0, 0, time.UTC)) || first.Kp != 2.33 || first.Predicted {
		t.Errorf("first = %+v", first)
	}
	if !last.Start.Equal(time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC)) || last.Kp != 2 || !last.Predicted {
		t.Errorf("last = %+v", last)
	}
}

func TestFetchReportsStatus(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "down", http.StatusServiceUnavailable)
	}))
	defer srv.Close()
	_, err := NewClient(srv.URL).FetchKpForecast(context.Background())
	if err == nil || !strings.Contains(err.Error(), "503") {
		t.Fatalf("err = %v, want a 503 error", err)
	}
}
