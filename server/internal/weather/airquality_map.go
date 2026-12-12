package weather

import (
	"context"
	"errors"
	"fmt"
	"math"
	"time"

	"wby/internal/airquality"
)

// ErrAirQualityMapUnavailable is returned for an hour the model grid does not
// cover, or before the first grid is fetched.
var ErrAirQualityMapUnavailable = errors.New("no air quality map for this hour")

type AirQualityReadingStore interface {
	AirQualityReadings(ctx context.Context, from, to time.Time) ([]airquality.Reading, error)
}

// SetAirQualityMap enables GetAirQualityMap with the model grid and the
// stored station readings.
func (s *Service) SetAirQualityMap(grid *airquality.GridFeed, readings AirQualityReadingStore) {
	s.airQualityGrid = grid
	s.airQualityReadings = readings
}

// AirQualityMap is the model's index over Finland for one hour, as
// IndexValue, with the station readings of that hour.
type AirQualityMap struct {
	Time     time.Time
	Origin   time.Time
	Grid     *FieldGrid
	Stations []airquality.Reading
}

// GetAirQualityMap returns the hour containing at; a zero at is the current
// hour, whose stations are each one's newest reading of the last three hours.
// Stations are left out of future hours.
func (s *Service) GetAirQualityMap(ctx context.Context, at time.Time) (*AirQualityMap, error) {
	if s.airQualityGrid == nil {
		return nil, ErrAirQualityDisabled
	}
	now := time.Now()
	current := now.UTC().Truncate(time.Hour)
	hour := current
	if !at.IsZero() {
		hour = at.UTC().Truncate(time.Hour)
	}
	grid := s.airQualityGrid.Grid()
	if grid == nil {
		return nil, ErrAirQualityMapUnavailable
	}
	values, ok := grid.Hours[hour]
	if !ok {
		return nil, ErrAirQualityMapUnavailable
	}

	out := &AirQualityMap{Time: hour, Origin: grid.Origin, Grid: northFirst(grid, values)}
	if hour.After(current) || s.airQualityReadings == nil {
		return out, nil
	}
	from, to := hour, hour
	if at.IsZero() {
		from, to = now.Add(-airQualityObservationMaxAge), now
	}
	stations, err := s.airQualityReadings.AirQualityReadings(ctx, from, to)
	if err != nil {
		return nil, fmt.Errorf("air quality map: %w", err)
	}
	out.Stations = stations
	return out, nil
}

// northFirst lays one hour of the index grid out as a FieldGrid, whose row 0
// is the northernmost. Values become the middle of their 0.01 step: never on
// a level bound, where contours would follow the cells, and never rounded up
// into the next level.
func northFirst(g *airquality.IndexGrid, values []float32) *FieldGrid {
	out := &FieldGrid{
		Rows:      g.Rows,
		Cols:      g.Cols,
		MinLat:    g.MinLat,
		MaxLat:    g.MaxLat,
		MinLon:    g.MinLon,
		MaxLon:    g.MaxLon,
		Values:    make([]float32, len(values)),
		FetchedAt: g.FetchedAt,
	}
	for r := range g.Rows {
		row := values[(g.Rows-1-r)*g.Cols : (g.Rows-r)*g.Cols]
		for c, v := range row {
			out.Values[r*g.Cols+c] = float32(math.Floor(float64(v)*100)/100 + 0.005)
		}
	}
	return out
}
