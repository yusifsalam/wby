package api

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
	"wby/internal/weather"
)

func TestParseMapTemperatureRequest_Valid(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/v1/map/precipitation/forecast?bbox=24.7,60.1,25.2,60.4&width=390&height=844", nil)

	got, err := parseMapTemperatureRequest(req)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if got.MinLon != 24.7 || got.MinLat != 60.1 || got.MaxLon != 25.2 || got.MaxLat != 60.4 {
		t.Fatalf("unexpected bbox: %+v", got)
	}
	if got.Width != 390 || got.Height != 844 {
		t.Fatalf("unexpected dimensions: %+v", got)
	}
}

func TestParseMapTemperatureRequest_InvalidBBox(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/v1/map/precipitation/forecast?bbox=bad&width=390&height=844", nil)
	_, err := parseMapTemperatureRequest(req)
	if err == nil {
		t.Fatal("expected error")
	}
}

type fakeWeatherService struct {
	samples *weather.TemperatureSamplesResponse
	err     error
}

func (f fakeWeatherService) GetWeather(ctx context.Context, lat, lon float64) (*weather.WeatherResponse, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetHourlyForecast(ctx context.Context, lat, lon float64) (*weather.HourlyForecastResponse, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetTemperatureSamples(ctx context.Context) (*weather.TemperatureSamplesResponse, error) {
	if f.samples != nil {
		return f.samples, nil
	}
	panic("not used in this test")
}

func (f fakeWeatherService) GetTemperatureSamplesAt(ctx context.Context, at time.Time) (*weather.TemperatureSamplesResponse, error) {
	if f.err != nil {
		return nil, f.err
	}
	if f.samples != nil {
		return f.samples, nil
	}
	panic("not used in this test")
}

func (f fakeWeatherService) GetPrecipitationForecastGrid(ctx context.Context, req weather.PrecipitationOverlayRequest) (*weather.PrecipitationForecastGrid, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetPrecipitationObservationGrid(ctx context.Context, req weather.PrecipitationOverlayRequest) (*weather.PrecipitationForecastGrid, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetPrecipitationNowcastGrid(ctx context.Context, req weather.PrecipitationOverlayRequest) (*weather.PrecipitationForecastGrid, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetPrecipitationNowcastPoint(ctx context.Context, lat, lon float64) (*weather.PrecipitationNowcastPoint, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetClimateNormals(ctx context.Context, lat, lon float64, currentTemp *float64) (*weather.Station, float64, []weather.ClimateNormal, weather.InterpolatedNormal, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetDailyClimateNormals(ctx context.Context, lat, lon float64, currentTemp *float64, now time.Time) (*weather.DailyNormalsResult, error) {
	return nil, nil
}

func (f fakeWeatherService) GetLeaderboard(ctx context.Context, lat, lon float64, timeframe string) ([]weather.LeaderboardEntry, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetAurora(ctx context.Context, lat, lon float64) (*weather.AuroraResponse, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetAuroraMap(ctx context.Context) (*weather.AuroraMap, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetWarnings(ctx context.Context, lat, lon float64) (*weather.WarningsResponse, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetWarningsMap(ctx context.Context) (*weather.WarningsMap, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetAirQuality(ctx context.Context, lat, lon float64) (*weather.AirQualityResponse, error) {
	panic("not used in this test")
}

func (f fakeWeatherService) GetAirQualityMap(ctx context.Context, at time.Time) (*weather.AirQualityMap, error) {
	panic("not used in this test")
}
