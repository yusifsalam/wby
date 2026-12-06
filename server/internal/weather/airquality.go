package weather

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"time"

	"wby/internal/airquality"
)

var (
	ErrAirQualityDisabled = errors.New("air quality not available")
	// ErrAirQualityUnavailable is returned when a place has neither a station
	// near it nor a model forecast.
	ErrAirQualityUnavailable = errors.New("no air quality data")
)

const (
	airQualityStationRadiusKm   = 10.0
	airQualityObservationMaxAge = 3 * time.Hour
	airQualityForecastTTL       = time.Hour
	// airQualityCell is the grid the model forecast is fetched and cached on,
	// in degrees.
	airQualityCell = 0.1
	// airQualityMinDayHours is how many forecast hours the last day needs to
	// be summarized; the model run ends partway through a day.
	airQualityMinDayHours = 12
)

type AirQualityStore interface {
	AirQualityNear(ctx context.Context, lat, lon, radiusKm float64, since time.Time) ([]airquality.NearStation, error)
}

type AirQualityForecastFetcher interface {
	FetchAirQualityForecast(ctx context.Context, lat, lon float64) ([]airquality.Hour, error)
}

// SetAirQuality enables GetAirQuality with the stored station observations
// and the model forecast.
func (s *Service) SetAirQuality(store AirQualityStore, forecast AirQualityForecastFetcher) {
	s.airQualityStore = store
	s.airQualityForecast = forecast
	s.airQualityCache = NewCache[airQualityForecast](airQualityForecastTTL).Limit(maxCachedCells)
}

type airQualityForecast struct {
	hours     []airquality.Hour
	fetchedAt time.Time
}

// AirQualityReading is the index of one hour with the concentrations behind
// it. Dominant is empty when no measured pollutant explains the index.
type AirQualityReading struct {
	Time     time.Time
	Index    airquality.Level
	Dominant airquality.Pollutant
	airquality.Concentrations
}

// AirQualityDay is the worst forecast hour of one local calendar day. Date
// carries the calendar date only (UTC midnight).
type AirQualityDay struct {
	Date     time.Time
	Index    airquality.Level
	Dominant airquality.Pollutant
}

// AirQualityResponse is the air quality at one place. Station is the station
// Current was measured at; nil when Current is the model's current hour.
type AirQualityResponse struct {
	Timezone          string
	Current           AirQualityReading
	Station           *airquality.NearStation
	ForecastFetchedAt time.Time
	Hourly            []AirQualityReading
	Days              []AirQualityDay
}

func (s *Service) GetAirQuality(ctx context.Context, lat, lon float64) (*AirQualityResponse, error) {
	if !inCoverage(lat, lon) {
		return nil, ErrOutOfCoverage
	}
	if s.airQualityStore == nil {
		return nil, ErrAirQualityDisabled
	}
	now := time.Now()
	near, err := s.airQualityStore.AirQualityNear(ctx, lat, lon, airQualityStationRadiusKm, now.Add(-airQualityObservationMaxAge))
	if err != nil {
		return nil, fmt.Errorf("air quality: %w", err)
	}
	forecast, err := s.airQualityForecastAt(ctx, lat, lon)
	if err != nil {
		return nil, fmt.Errorf("air quality: %w", err)
	}

	resp := &AirQualityResponse{
		Timezone:          DefaultPlaceTimezone,
		ForecastFetchedAt: forecast.fetchedAt,
		Hourly:            airQualityHourly(forecast.hours, now),
	}
	resp.Days = airQualityDays(resp.Hourly, placeLocation(resp.Timezone))

	switch {
	case len(near) > 0:
		station := near[0]
		resp.Station = &station
		resp.Current = AirQualityReading{
			Time:           station.Time,
			Index:          station.Index,
			Dominant:       station.Concentrations.Dominant(station.Index),
			Concentrations: station.Concentrations,
		}
	case len(resp.Hourly) > 0 && !resp.Hourly[0].Time.After(now):
		resp.Current = resp.Hourly[0]
	default:
		return nil, ErrAirQualityUnavailable
	}
	return resp, nil
}

// airQualityForecastAt returns the model forecast of the place's cell, empty
// when FMI cannot be reached; the error is the caller's context ending.
func (s *Service) airQualityForecastAt(ctx context.Context, lat, lon float64) (airQualityForecast, error) {
	cellLat := math.Round(lat/airQualityCell) * airQualityCell
	cellLon := math.Round(lon/airQualityCell) * airQualityCell
	key := fmt.Sprintf("%.1f,%.1f", cellLat, cellLon)
	if cached, ok := s.airQualityCache.Get(key); ok {
		return cached, nil
	}
	forecast, _, err := s.airQualityFlight.Do(ctx, key, func(ctx context.Context) (airQualityForecast, error) {
		hours, err := s.airQualityForecast.FetchAirQualityForecast(ctx, cellLat, cellLon)
		if err != nil || len(hours) == 0 {
			slog.Warn("air quality forecast unavailable", "err", err, "lat", cellLat, "lon", cellLon)
			s.airQualityCache.SetTTL(key, airQualityForecast{}, upstreamRetryAfter)
			return airQualityForecast{}, nil
		}
		forecast := airQualityForecast{hours: hours, fetchedAt: time.Now()}
		s.airQualityCache.Set(key, forecast)
		return forecast, nil
	})
	return forecast, err
}

// airQualityHourly rates the model hours from the current hour onwards.
func airQualityHourly(hours []airquality.Hour, now time.Time) []AirQualityReading {
	from := now.UTC().Truncate(time.Hour)
	out := make([]AirQualityReading, 0, len(hours))
	for _, h := range hours {
		if h.Time.Before(from) {
			continue
		}
		index, dominant := h.Concentrations.Index()
		if index == 0 {
			continue
		}
		out = append(out, AirQualityReading{Time: h.Time, Index: index, Dominant: dominant, Concentrations: h.Concentrations})
	}
	return out
}

// airQualityDays takes the worst hour of each local calendar day. The last
// day is left out when the forecast covers too little of it.
func airQualityDays(hourly []AirQualityReading, loc *time.Location) []AirQualityDay {
	var days []AirQualityDay
	var counts []int
	for _, h := range hourly {
		y, m, d := h.Time.In(loc).Date()
		date := time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
		if n := len(days); n == 0 || !days[n-1].Date.Equal(date) {
			days = append(days, AirQualityDay{Date: date})
			counts = append(counts, 0)
		}
		last := &days[len(days)-1]
		counts[len(counts)-1]++
		if h.Index > last.Index {
			last.Index, last.Dominant = h.Index, h.Dominant
		}
	}
	if n := len(days); n > 1 && counts[n-1] < airQualityMinDayHours {
		days = days[:n-1]
	}
	return days
}
