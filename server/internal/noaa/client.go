// Package noaa reads NOAA Space Weather Prediction Center products.
package noaa

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"slices"
	"time"

	"wby/internal/aurora"
)

const (
	maxBody        = 8 << 20
	errorBodyLimit = 512
)

// Ovation grid area kept from the global product: Finland with a margin.
const (
	ovationMinLat = 55
	ovationMaxLat = 75
	ovationMinLon = 15
	ovationMaxLon = 35
)

type Client struct {
	baseURL    string
	httpClient *http.Client
}

func NewClient(baseURL string) *Client {
	return &Client{baseURL: baseURL, httpClient: &http.Client{Timeout: 30 * time.Second}}
}

func (c *Client) get(ctx context.Context, path string, v any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+path, nil)
	if err != nil {
		return err
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, errorBodyLimit))
		return fmt.Errorf("SWPC %s returned %d: %s", path, resp.StatusCode, body)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxBody+1))
	if err != nil {
		return fmt.Errorf("read SWPC %s: %w", path, err)
	}
	if len(data) > maxBody {
		return fmt.Errorf("SWPC %s response exceeds %d bytes", path, maxBody)
	}
	if err := json.Unmarshal(data, v); err != nil {
		return fmt.Errorf("decode SWPC %s: %w", path, err)
	}
	return nil
}

// FetchOvation returns the latest OVATION aurora nowcast over Finland.
func (c *Client) FetchOvation(ctx context.Context) (aurora.Ovation, error) {
	var raw ovationJSON
	if err := c.get(ctx, "/json/ovation_aurora_latest.json", &raw); err != nil {
		return aurora.Ovation{}, err
	}
	return raw.grid()
}

type ovationJSON struct {
	ObservationTime string       `json:"Observation Time"`
	ForecastTime    string       `json:"Forecast Time"`
	Coordinates     [][3]float64 `json:"coordinates"`
}

func (r ovationJSON) grid() (aurora.Ovation, error) {
	observed, err := time.Parse(time.RFC3339, r.ObservationTime)
	if err != nil {
		return aurora.Ovation{}, fmt.Errorf("ovation observation time: %w", err)
	}
	forecast, err := time.Parse(time.RFC3339, r.ForecastTime)
	if err != nil {
		return aurora.Ovation{}, fmt.Errorf("ovation forecast time: %w", err)
	}
	g := aurora.Ovation{
		ObservedAt: observed,
		ForecastAt: forecast,
		MinLat:     ovationMinLat,
		MinLon:     ovationMinLon,
		Lats:       ovationMaxLat - ovationMinLat + 1,
		Lons:       ovationMaxLon - ovationMinLon + 1,
	}
	g.Values = make([]float64, g.Lats*g.Lons)
	for i := range g.Values {
		g.Values[i] = math.NaN()
	}
	filled := 0
	for _, p := range r.Coordinates {
		lon, lat := int(p[0]), int(p[1])
		if float64(lon) != p[0] || float64(lat) != p[1] ||
			lat < ovationMinLat || lat > ovationMaxLat || lon < ovationMinLon || lon > ovationMaxLon {
			continue
		}
		i := (lat-ovationMinLat)*g.Lons + lon - ovationMinLon
		if math.IsNaN(g.Values[i]) {
			filled++
		}
		g.Values[i] = p[2]
	}
	if filled < len(g.Values) {
		return aurora.Ovation{}, fmt.Errorf("ovation grid covers %d of %d points over Finland", filled, len(g.Values))
	}
	return g, nil
}

// FetchKpForecast returns NOAA's planetary Kp series: the past week observed
// and estimated, the next three days predicted, in three-hour periods.
func (c *Client) FetchKpForecast(ctx context.Context) ([]aurora.KpPeriod, error) {
	var raw []struct {
		TimeTag  string   `json:"time_tag"`
		Kp       *float64 `json:"kp"`
		Observed string   `json:"observed"`
	}
	if err := c.get(ctx, "/products/noaa-planetary-k-index-forecast.json", &raw); err != nil {
		return nil, err
	}
	out := make([]aurora.KpPeriod, 0, len(raw))
	for _, r := range raw {
		if r.Kp == nil {
			continue
		}
		t, err := time.ParseInLocation("2006-01-02T15:04:05", r.TimeTag, time.UTC)
		if err != nil {
			return nil, fmt.Errorf("kp time %q: %w", r.TimeTag, err)
		}
		out = append(out, aurora.KpPeriod{Start: t, Kp: *r.Kp, Predicted: r.Observed == "predicted"})
	}
	if len(out) == 0 {
		return nil, fmt.Errorf("kp forecast is empty")
	}
	slices.SortFunc(out, func(a, b aurora.KpPeriod) int { return a.Start.Compare(b.Start) })
	return out, nil
}
