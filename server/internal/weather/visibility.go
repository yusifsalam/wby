package weather

import (
	"context"
	"fmt"
	"log/slog"
	"time"
)

// VisibilityForecastFetcher supplies Harmonie's hourly visibility forecast.
// Optional on the FMI client.
type VisibilityForecastFetcher interface {
	FetchVisibilityForecast(ctx context.Context, lat, lon float64, start, end time.Time) ([]TimeValue, error)
}

// VisibilityHistoryStore reads observed visibility, one value per hour (the
// first observation in it), keyed by FMISID. Optional on the store.
type VisibilityHistoryStore interface {
	HourlyVisibility(ctx context.Context, fmisids []int, from, to time.Time) (map[int][]TimeValue, error)
}

const observedVisibilityTTL = 5 * time.Minute

// fetchVisibilityForecast returns Harmonie visibility by hour, or nil when the
// client has no visibility source or the fetch fails.
func (s *Service) fetchVisibilityForecast(ctx context.Context, gridLat, gridLon float64, from time.Time) map[time.Time]float64 {
	if s.visibilityForecast == nil {
		return nil
	}
	end := from.Add(time.Duration(HourlyForecastHours-1) * time.Hour)
	values, err := s.visibilityForecast.FetchVisibilityForecast(ctx, gridLat, gridLon, from, end)
	if err != nil {
		slog.Warn("visibility forecast unavailable", "err", err, "lat", gridLat, "lon", gridLon)
		return nil
	}
	byHour := make(map[time.Time]float64, len(values))
	for _, v := range values {
		byHour[v.Time.UTC().Truncate(time.Hour)] = v.Value
	}
	return byHour
}

// applyVisibility sets each hour's visibility from byHour, or, when the fetch
// failed, keeps the value an earlier fetch stored for that hour.
func applyVisibility(hourly []HourlyForecast, byHour map[time.Time]float64, persisted []HourlyForecast) {
	if byHour == nil {
		byHour = make(map[time.Time]float64, len(persisted))
		for _, h := range persisted {
			if h.Visibility != nil {
				byHour[h.Time.UTC().Truncate(time.Hour)] = *h.Visibility
			}
		}
	}
	for i := range hourly {
		if v, ok := byHour[hourly[i].Time.UTC().Truncate(time.Hour)]; ok {
			hourly[i].Visibility = &v
		}
	}
}

// observedVisibility returns today's hourly visibility so far from the nearest
// station within stationSearchRadiusKm that reported any.
func (s *Service) observedVisibility(ctx context.Context, gridLat, gridLon float64, timezone string) *ObservedVisibility {
	history, ok := s.store.(VisibilityHistoryStore)
	if !ok {
		return nil
	}
	cacheKey := fmt.Sprintf("%.2f,%.2f", gridLat, gridLon)
	if cached, ok := s.observedVisibilityCache.Get(cacheKey); ok {
		return cached
	}

	candidates, err := s.store.NearestStations(ctx, gridLat, gridLon, stationSearchRadiusKm, stationCandidateLimit)
	if err != nil {
		slog.Warn("observed visibility: nearest stations failed", "err", err, "lat", gridLat, "lon", gridLon)
		return nil
	}
	ids := make([]int, len(candidates))
	for i, c := range candidates {
		ids[i] = c.FMISID
	}
	now := time.Now()
	byStation, err := history.HourlyVisibility(ctx, ids, startOfLocalDay(now, timezone), now)
	if err != nil {
		slog.Warn("observed visibility failed", "err", err, "lat", gridLat, "lon", gridLon)
		return nil
	}

	var result *ObservedVisibility
	for _, c := range candidates {
		if hourly := byStation[c.FMISID]; len(hourly) > 0 {
			result = &ObservedVisibility{Station: c, Hourly: hourly}
			break
		}
	}
	s.observedVisibilityCache.Set(cacheKey, result)
	return result
}
