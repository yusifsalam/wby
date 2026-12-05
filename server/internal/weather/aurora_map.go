package weather

import (
	"context"
	"errors"
	"math"
	"time"

	"wby/internal/aurora"
)

var ErrAuroraMapStale = errors.New("aurora nowcast is stale")

const (
	auroraMapMinLat = 58.8
	auroraMapMaxLat = 71.7
	auroraMapMinLon = 18.8
	auroraMapMaxLon = 32.2
	auroraMapStep   = 0.1
)

// AuroraMap is NOAA's OVATION probability over Finland, percent, faded by
// darkness at the forecast time.
type AuroraMap struct {
	ObservedAt time.Time
	ForecastAt time.Time
	Max        float64
	Grid       *FieldGrid
}

// GetAuroraMap samples the latest OVATION grid over the map extent. A cell
// counts only as far as the sky is dark: none while the sun is above −6°,
// all of it from −12° down.
func (s *Service) GetAuroraMap(ctx context.Context) (*AuroraMap, error) {
	if s.auroraFeed == nil {
		return nil, ErrAuroraDisabled
	}
	o := s.auroraFeed.Ovation()
	if o == nil {
		return nil, ErrAuroraDisabled
	}
	if time.Since(o.ObservedAt) > maxOvationAge {
		return nil, ErrAuroraMapStale
	}
	return auroraMap(o), nil
}

func auroraMap(o *aurora.Ovation) *AuroraMap {
	rows := int(math.Round((auroraMapMaxLat-auroraMapMinLat)/auroraMapStep)) + 1
	cols := int(math.Round((auroraMapMaxLon-auroraMapMinLon)/auroraMapStep)) + 1
	grid := &FieldGrid{
		Rows:       rows,
		Cols:       cols,
		MinLat:     auroraMapMinLat,
		MaxLat:     auroraMapMaxLat,
		MinLon:     auroraMapMinLon,
		MaxLon:     auroraMapMaxLon,
		Values:     make([]float32, rows*cols),
		ObservedAt: o.ObservedAt,
	}
	out := &AuroraMap{ObservedAt: o.ObservedAt, ForecastAt: o.ForecastAt, Grid: grid}
	for r := range rows {
		lat := auroraMapMaxLat - float64(r)*auroraMapStep
		for c := range cols {
			lon := auroraMapMinLon + float64(c)*auroraMapStep
			p, ok := o.Value(lat, lon)
			if !ok {
				grid.Values[r*cols+c] = float32(math.NaN())
				continue
			}
			sky := aurora.Sky{SunElevation: aurora.SolarElevation(o.ForecastAt, lat, lon)}
			v := p * sky.Darkness()
			grid.Values[r*cols+c] = float32(v)
			out.Max = max(out.Max, v)
		}
	}
	return out
}
