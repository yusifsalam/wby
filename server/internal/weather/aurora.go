package weather

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"time"

	"wby/internal/aurora"
)

var ErrAuroraDisabled = errors.New("aurora data not available")

type AuroraStore interface {
	RIndexSince(ctx context.Context, since time.Time) ([]aurora.RValue, error)
}

// SetAurora enables GetAurora with the stored R-index and the NOAA feed.
func (s *Service) SetAurora(store AuroraStore, feed *aurora.Feed) {
	s.auroraStore = store
	s.auroraFeed = feed
}

const (
	auroraHistory   = 24 * time.Hour
	maxRIndexAge    = 20 * time.Minute
	maxOvationAge   = 30 * time.Minute
	auroraNights    = 3
	nightStartHour  = 12
	sunSampleInHour = 30 * time.Minute
)

type AuroraResponse struct {
	GeomagneticLatitude float64
	KpThreshold         int
	Timezone            string
	Now                 *AuroraNow
	NextHour            *AuroraNextHour
	Nights              []AuroraNight
	History             *AuroraHistory
}

// AuroraStationR is one station's latest R-index.
type AuroraStationR struct {
	Station aurora.Station
	R       float64
	Time    time.Time
}

// AuroraNow is the R-index nowcast: the stations bracketing the place's
// geomagnetic latitude, interpolated between them.
type AuroraNow struct {
	Time     time.Time
	Activity aurora.Level
	Chance   aurora.Level
	Sky      aurora.Sky
	Stations []AuroraStationR
}

// AuroraNextHour is NOAA's OVATION nowcast at the place.
type AuroraNextHour struct {
	ObservedAt  time.Time
	ForecastAt  time.Time
	Probability float64
	Activity    aurora.Level
	Chance      aurora.Level
	Sky         aurora.Sky
}

// AuroraNight rates one night, from noon on Date to noon the next day, by
// the Kp forecast over its dark hours.
type AuroraNight struct {
	Date      time.Time
	DarkHours int
	Activity  aurora.Level
	Chance    aurora.Level
	BestHour  *time.Time
	Hours     []AuroraHour
}

type AuroraHour struct {
	Time      time.Time
	Kp        float64
	Predicted bool
	Activity  aurora.Level
	Chance    aurora.Level
	Sky       aurora.Sky
}

// AuroraHistory is the R-index series of the station nearest the place in
// geomagnetic latitude.
type AuroraHistory struct {
	Station aurora.Station
	Values  []TimeValue
}

func (s *Service) GetAurora(ctx context.Context, lat, lon float64) (*AuroraResponse, error) {
	if !inCoverage(lat, lon) {
		return nil, ErrOutOfCoverage
	}
	if s.auroraStore == nil || s.auroraFeed == nil {
		return nil, ErrAuroraDisabled
	}
	now := time.Now()
	values, err := s.auroraStore.RIndexSince(ctx, now.Add(-auroraHistory))
	if err != nil {
		return nil, fmt.Errorf("r-index: %w", err)
	}

	gridLat, gridLon := snapToGrid(lat, lon)
	hourly, timezone, err := s.placeHourly(ctx, gridLat, gridLon)
	if err != nil {
		if ctx.Err() != nil {
			return nil, err
		}
		slog.Warn("aurora without cloud forecast", "err", err, "lat", gridLat, "lon", gridLon)
	}
	clouds := hourlyClouds(hourly)

	var observedCloud *float64
	if current, err := s.currentConditions(ctx, lat, lon); err == nil {
		observedCloud = oktasPercent(current.Observation.TotalCloudCover)
	} else if ctx.Err() != nil {
		return nil, err
	}

	geomag := aurora.GeomagneticLatitude(lat, lon)
	resp := &AuroraResponse{
		GeomagneticLatitude: geomag,
		KpThreshold:         aurora.KpThreshold(geomag),
		Timezone:            timezone,
	}
	if n := auroraNow(values, geomag, now); n != nil {
		cloud := observedCloud
		if cloud == nil {
			cloud = clouds.at(now)
		}
		n.Sky = aurora.Sky{SunElevation: aurora.SolarElevation(now, lat, lon), CloudCover: cloud}
		n.Chance = n.Sky.Chance(n.Activity)
		resp.Now = n
	}
	resp.History = rIndexHistory(values, geomag)
	resp.NextHour = auroraNextHour(s.auroraFeed.Ovation(), lat, lon, now, clouds)
	resp.Nights = auroraNightsAt(s.auroraFeed.Kp(), lat, lon, resp.KpThreshold, now, placeLocation(timezone), clouds)
	return resp, nil
}

// RecentRIndex returns the R-index values fresh enough to rate the aurora
// now.
func (s *Service) RecentRIndex(ctx context.Context) ([]aurora.RValue, error) {
	if s.auroraStore == nil {
		return nil, ErrAuroraDisabled
	}
	values, err := s.auroraStore.RIndexSince(ctx, time.Now().Add(-maxRIndexAge))
	if err != nil {
		return nil, fmt.Errorf("r-index: %w", err)
	}
	return values, nil
}

// AuroraChanceNow rates the aurora chance at a place from values, the recent
// R-index of every station. The sky is looked up only where the chance under
// a clear sky reaches atLeast, since cloud can only lower it.
func (s *Service) AuroraChanceNow(ctx context.Context, lat, lon float64, values []aurora.RValue, atLeast aurora.Level) (aurora.Level, error) {
	if !inCoverage(lat, lon) {
		return aurora.None, ErrOutOfCoverage
	}
	now := time.Now()
	n := auroraNow(values, aurora.GeomagneticLatitude(lat, lon), now)
	if n == nil {
		return aurora.None, nil
	}
	sky := aurora.Sky{SunElevation: aurora.SolarElevation(now, lat, lon)}
	if clear := sky.Chance(n.Activity); clear == aurora.None || clear < atLeast {
		return clear, nil
	}
	cloud, err := s.cloudCoverNow(ctx, lat, lon, now)
	if err != nil {
		return aurora.None, err
	}
	sky.CloudCover = cloud
	return sky.Chance(n.Activity), nil
}

// cloudCoverNow is the observed cloud cover at a place, percent, or the
// forecast for the hour where no station nearby reports it; nil when neither
// is known.
func (s *Service) cloudCoverNow(ctx context.Context, lat, lon float64, now time.Time) (*float64, error) {
	if current, err := s.currentConditions(ctx, lat, lon); err == nil {
		if cloud := oktasPercent(current.Observation.TotalCloudCover); cloud != nil {
			return cloud, nil
		}
	} else if ctx.Err() != nil {
		return nil, err
	}
	gridLat, gridLon := snapToGrid(lat, lon)
	hourly, _, err := s.placeHourly(ctx, gridLat, gridLon)
	if err != nil {
		if ctx.Err() != nil {
			return nil, err
		}
		slog.Warn("aurora chance without cloud forecast", "err", err, "lat", gridLat, "lon", gridLon)
		return nil, nil
	}
	return hourlyClouds(hourly).at(now), nil
}

// placeHourly is the place's hourly forecast with its timezone.
func (s *Service) placeHourly(ctx context.Context, gridLat, gridLon float64) ([]HourlyForecast, string, error) {
	_, timezone, err := s.getForecast(ctx, gridLat, gridLon)
	if err != nil {
		if ctx.Err() != nil {
			return nil, "", fmt.Errorf("forecast: %w", err)
		}
		slog.Warn("daily forecast unavailable, using the known place timezone", "err", err, "lat", gridLat, "lon", gridLon)
		timezone = s.cachedTimezoneForKey(fmt.Sprintf("%.2f,%.2f", gridLat, gridLon))
	}
	hourly, err := s.getHourlyForecast(ctx, gridLat, gridLon, timezone)
	if err != nil {
		return nil, timezone, fmt.Errorf("hourly forecast: %w", err)
	}
	return hourly, timezone, nil
}

func oktasPercent(oktas *float64) *float64 {
	if oktas == nil {
		return nil
	}
	pct := math.Min(*oktas, 8) * 12.5
	return &pct
}

// cloudForecast is the forecast cloud cover that hides the aurora, by hour:
// middle and low cloud, or the total where that is missing.
type cloudForecast map[time.Time]float64

func hourlyClouds(hourly []HourlyForecast) cloudForecast {
	out := cloudForecast{}
	for _, h := range hourly {
		switch {
		case h.LowCloud != nil:
			out[h.Time.UTC()] = *h.LowCloud
		case h.CloudCover != nil:
			out[h.Time.UTC()] = *h.CloudCover
		}
	}
	return out
}

func (c cloudForecast) at(t time.Time) *float64 {
	v, ok := c[t.UTC().Truncate(time.Hour)]
	if !ok {
		return nil
	}
	return &v
}

// auroraNow interpolates the latest fresh R-index of the stations just south
// and north of the place in geomagnetic latitude, as fractions of each
// station's thresholds.
func auroraNow(values []aurora.RValue, geomag float64, now time.Time) *AuroraNow {
	latest := map[string]aurora.RValue{}
	for _, v := range values {
		if now.Sub(v.Time) <= maxRIndexAge && v.Time.After(latest[v.Station].Time) {
			latest[v.Station] = v
		}
	}
	var south, north *AuroraStationR
	var southLat, northLat float64
	for _, st := range aurora.Stations {
		v, ok := latest[st.Code]
		if !ok {
			continue
		}
		m := aurora.GeomagneticLatitude(st.Lat, st.Lon)
		r := &AuroraStationR{Station: st, R: v.R, Time: v.Time}
		if m <= geomag && (south == nil || m > southLat) {
			south, southLat = r, m
		}
		if m >= geomag && (north == nil || m < northLat) {
			north, northLat = r, m
		}
	}
	if south == nil && north == nil {
		return nil
	}

	ratios := func(r *AuroraStationR) (float64, float64) {
		return r.R / r.Station.Lower, r.R / r.Station.Upper
	}
	var used []AuroraStationR
	var lower, upper float64
	switch {
	case south == nil || north == nil || south.Station.Code == north.Station.Code:
		only := south
		if only == nil {
			only = north
		}
		used = []AuroraStationR{*only}
		lower, upper = ratios(only)
	default:
		w := (geomag - southLat) / (northLat - southLat)
		ls, us := ratios(south)
		ln, un := ratios(north)
		lower, upper = (1-w)*ls+w*ln, (1-w)*us+w*un
		used = []AuroraStationR{*north, *south}
	}

	t := used[0].Time
	for _, u := range used[1:] {
		if u.Time.Before(t) {
			t = u.Time
		}
	}
	return &AuroraNow{Time: t, Activity: aurora.RLevel(lower, upper), Stations: used}
}

// rIndexHistory is the series of the station with values nearest the place
// in geomagnetic latitude; nil when no station has any.
func rIndexHistory(values []aurora.RValue, geomag float64) *AuroraHistory {
	has := map[string]bool{}
	for _, v := range values {
		has[v.Station] = true
	}
	var st aurora.Station
	best := math.Inf(1)
	for _, s := range aurora.Stations {
		if d := math.Abs(aurora.GeomagneticLatitude(s.Lat, s.Lon) - geomag); has[s.Code] && d < best {
			st, best = s, d
		}
	}
	if math.IsInf(best, 1) {
		return nil
	}
	h := &AuroraHistory{Station: st}
	for _, v := range values {
		if v.Station == st.Code {
			h.Values = append(h.Values, TimeValue{Time: v.Time, Value: v.R})
		}
	}
	return h
}

func auroraNextHour(o *aurora.Ovation, lat, lon float64, now time.Time, clouds cloudForecast) *AuroraNextHour {
	if o == nil || now.Sub(o.ObservedAt) > maxOvationAge {
		return nil
	}
	p, ok := o.Value(lat, lon)
	if !ok {
		return nil
	}
	n := &AuroraNextHour{
		ObservedAt:  o.ObservedAt,
		ForecastAt:  o.ForecastAt,
		Probability: p,
		Activity:    aurora.OvationLevel(p),
		Sky:         aurora.Sky{SunElevation: aurora.SolarElevation(o.ForecastAt, lat, lon), CloudCover: clouds.at(o.ForecastAt)},
	}
	n.Chance = n.Sky.Chance(n.Activity)
	return n
}

// auroraNightsAt rates tonight and the following nights the Kp forecast
// reaches. Tonight is the night that started at the last local noon.
func auroraNightsAt(kp []aurora.KpPeriod, lat, lon float64, threshold int, now time.Time, loc *time.Location, clouds cloudForecast) []AuroraNight {
	local := now.In(loc)
	day := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, loc)
	if local.Hour() < nightStartHour {
		day = day.AddDate(0, 0, -1)
	}
	from := now.Truncate(time.Hour)

	var nights []AuroraNight
	for i := 0; i <= auroraNights && len(nights) < auroraNights; i++ {
		date := day.AddDate(0, 0, i)
		start := date.Add(nightStartHour * time.Hour)
		end := date.AddDate(0, 0, 1).Add(nightStartHour * time.Hour)
		night := AuroraNight{Date: time.Date(date.Year(), date.Month(), date.Day(), 0, 0, 0, 0, time.UTC)}
		covered := false
		for h := start; h.Before(end); h = h.Add(time.Hour) {
			if h.Before(from) {
				continue
			}
			sky := aurora.Sky{SunElevation: aurora.SolarElevation(h.Add(sunSampleInHour), lat, lon), CloudCover: clouds.at(h)}
			p, ok := aurora.KpAt(kp, h)
			if ok {
				covered = true
			}
			if !sky.Dark() {
				continue
			}
			night.DarkHours++
			if !ok {
				continue
			}
			hour := AuroraHour{Time: h.UTC(), Kp: p.Kp, Predicted: p.Predicted, Activity: aurora.KpLevel(p.Kp, threshold), Sky: sky}
			hour.Chance = sky.Chance(hour.Activity)
			night.Hours = append(night.Hours, hour)
			night.Activity = max(night.Activity, hour.Activity)
			if hour.Chance > night.Chance {
				night.Chance = hour.Chance
				t := hour.Time
				night.BestHour = &t
			}
		}
		if !covered {
			break
		}
		if night.DarkHours == 0 && start.Before(now) {
			continue
		}
		nights = append(nights, night)
	}
	return nights
}
