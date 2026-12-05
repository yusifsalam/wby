package weather

import (
	"context"
	"math"
	"time"
)

// NowcastStep is the rain rate (mm/h) at one place for one 5-min frame. A nil
// rate means the place is outside radar coverage in that frame.
type NowcastStep struct {
	Time time.Time
	Rate *float64
}

// PrecipitationNowcastPoint is the rain-rate series at one place: the newest
// observed radar frame (Origin, the first step) followed by the cached nowcast
// frames out to RadarNowcastSpan from now.
type PrecipitationNowcastPoint struct {
	Origin time.Time
	Steps  []NowcastStep
}

// nowcastPointRadius is the cell radius of the block averaged around the
// place: 1 → 3×3 cells, about 4 km on the radar frame grid.
const nowcastPointRadius = 1

// GetPrecipitationNowcastPoint samples the cached radar and nowcast frames at
// one place. It reads only the frame caches the warm passes fill, never
// gribsvc. Returns ErrPrecipitationDisabled when the source is unconfigured or
// no recent observed frame is cached.
func (s *Service) GetPrecipitationNowcastPoint(ctx context.Context, lat, lon float64) (*PrecipitationNowcastPoint, error) {
	if s.radarPrecip == nil {
		return nil, ErrPrecipitationDisabled
	}

	now := time.Now().UTC()
	base := now.Truncate(radarFrameStep)
	var origin time.Time
	var originGrid *PrecipitationForecastGrid
	for i := 0; i < 4; i++ {
		at := base.Add(time.Duration(-i) * radarFrameStep)
		if cached, ok := s.radarPrecipCache.Get(radarGridKey(at)); ok {
			origin, originGrid = at, cached
			break
		}
	}
	if originGrid == nil {
		return nil, ErrPrecipitationDisabled
	}

	out := &PrecipitationNowcastPoint{
		Origin: origin,
		Steps:  []NowcastStep{{Time: origin, Rate: originGrid.Grid.sampleBlock(lat, lon, nowcastPointRadius)}},
	}
	end := base.Add(RadarNowcastSpan)
	for at := origin.Add(radarFrameStep); !at.After(end); at = at.Add(radarFrameStep) {
		cached, ok := s.radarPrecipCache.Get(nowcastGridKey(at))
		if !ok {
			continue
		}
		out.Steps = append(out.Steps, NowcastStep{Time: at, Rate: cached.Grid.sampleBlock(lat, lon, nowcastPointRadius)})
	}
	return out, nil
}

// sampleBlock returns the mean of the valid cells within radius cells of the
// cell nearest (lat, lon), or nil when the place is off the grid or every cell
// in the block is masked.
func (g *FieldGrid) sampleBlock(lat, lon float64, radius int) *float64 {
	if g == nil || g.Rows < 1 || g.Cols < 1 || len(g.Values) < g.Rows*g.Cols {
		return nil
	}
	if lat < g.MinLat || lat > g.MaxLat || lon < g.MinLon || lon > g.MaxLon {
		return nil
	}
	row, col := 0, 0
	if g.Rows > 1 && g.MaxLat > g.MinLat {
		row = int(math.Round((g.MaxLat - lat) / (g.MaxLat - g.MinLat) * float64(g.Rows-1)))
	}
	if g.Cols > 1 && g.MaxLon > g.MinLon {
		col = int(math.Round((lon - g.MinLon) / (g.MaxLon - g.MinLon) * float64(g.Cols-1)))
	}

	sum, n := 0.0, 0
	for r := max(row-radius, 0); r <= min(row+radius, g.Rows-1); r++ {
		for c := max(col-radius, 0); c <= min(col+radius, g.Cols-1); c++ {
			v := g.Values[r*g.Cols+c]
			if v != v {
				continue
			}
			sum += float64(v)
			n++
		}
	}
	if n == 0 {
		return nil
	}
	mean := math.Round(sum/float64(n)*100) / 100
	return &mean
}
