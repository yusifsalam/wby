package fmi

import (
	"context"
	"encoding/xml"
	"fmt"
	"math"
	"net/url"
	"slices"
	"strings"
	"time"

	"wby/internal/airquality"
)

const (
	airQualityObservationParameters = "AQINDEX_PT1H_avg,PM25_PT1H_avg,PM10_PT1H_avg,NO2_PT1H_avg,O3_PT1H_avg,SO2_PT1H_avg"
	airQualityForecastParameters    = "PM25Concentration,PM10Concentration,NO2Concentration,O3Concentration,SO2Concentration"
	airQualityForecastSpan          = 5 * 24 * time.Hour
)

// airQualityObservationQueries are the municipal networks and FMI's own
// background stations.
var airQualityObservationQueries = []string{
	"urban::observations::airquality::hourly::timevaluepair",
	"fmi::observations::airquality::hourly::timevaluepair",
}

// FetchAirQualityObservations returns the hourly air quality index and
// concentrations of every station from since onwards.
func (c *Client) FetchAirQualityObservations(ctx context.Context, since time.Time) ([]airquality.StationObservations, error) {
	var out []airquality.StationObservations
	for _, query := range airQualityObservationQueries {
		params := url.Values{
			"service":        {"WFS"},
			"version":        {"2.0.0"},
			"request":        {"getFeature"},
			"storedquery_id": {query},
			"parameters":     {airQualityObservationParameters},
			"starttime":      {since.UTC().Truncate(time.Hour).Format(time.RFC3339)},
		}
		data, err := c.fetchWithRetry(ctx, params)
		if err != nil {
			return nil, fmt.Errorf("fetch air quality observations: %w", err)
		}
		stations, err := ParseAirQualityObservations(data)
		if err != nil {
			return nil, err
		}
		out = append(out, stations...)
	}
	return out, nil
}

// FetchAirQualityForecast returns SILAM's hourly concentrations for a point
// from the current hour as far as the model run reaches.
func (c *Client) FetchAirQualityForecast(ctx context.Context, lat, lon float64) ([]airquality.Hour, error) {
	start := time.Now().UTC().Truncate(time.Hour)
	params := url.Values{
		"service":        {"WFS"},
		"version":        {"2.0.0"},
		"request":        {"getFeature"},
		"storedquery_id": {"fmi::forecast::silam::airquality::surface::point::timevaluepair"},
		"latlon":         {fmt.Sprintf("%f,%f", lat, lon)},
		"parameters":     {airQualityForecastParameters},
		"timestep":       {"60"},
		"starttime":      {start.Format(time.RFC3339)},
		"endtime":        {start.Add(airQualityForecastSpan).Format(time.RFC3339)},
	}
	data, err := c.fetch(ctx, params)
	if err != nil {
		return nil, fmt.Errorf("fetch air quality forecast: %w", err)
	}
	return ParseAirQualityForecast(data)
}

// ParseAirQualityObservations parses an air quality timevaluepair response
// into per-station hours. Hours with no values and stations without a
// position are dropped.
func ParseAirQualityObservations(data []byte) ([]airquality.StationObservations, error) {
	var fc featureCollection
	if err := xml.Unmarshal(data, &fc); err != nil {
		return nil, fmt.Errorf("unmarshal WFS air quality observations: %w", err)
	}

	type stationHours struct {
		station airquality.Station
		byTime  map[time.Time]*airquality.Observation
	}
	stations := make(map[int]*stationHours)
	var order []int
	for _, m := range fc.Members {
		fmisid, name, lat, lon, _ := extractStationInfo(m.Observation)
		if fmisid <= 0 || (lat == 0 && lon == 0) {
			continue
		}
		st, ok := stations[fmisid]
		if !ok {
			st = &stationHours{
				station: airquality.Station{FMISID: fmisid, Name: name, Lat: lat, Lon: lon},
				byTime:  make(map[time.Time]*airquality.Observation),
			}
			stations[fmisid] = st
			order = append(order, fmisid)
		}
		param := strings.ToUpper(extractParam(m.Observation.ObservedProperty.Href))
		for _, pt := range m.Observation.Result.TimeSeries.Points {
			t, err := time.Parse(time.RFC3339, pt.TVP.Time)
			if err != nil {
				continue
			}
			val := parseFloat(pt.TVP.Value)
			if val == nil {
				continue
			}
			t = t.UTC()
			o, ok := st.byTime[t]
			if !ok {
				o = &airquality.Observation{Time: t}
				st.byTime[t] = o
			}
			if param == "AQINDEX_PT1H_AVG" {
				if level := airquality.Level(math.Round(*val)); level.Valid() {
					o.Index = level
				}
				continue
			}
			setConcentration(&o.Concentrations, strings.TrimSuffix(param, "_PT1H_AVG"), val)
		}
	}

	out := make([]airquality.StationObservations, 0, len(order))
	for _, fmisid := range order {
		st := stations[fmisid]
		hours := make([]airquality.Observation, 0, len(st.byTime))
		for _, o := range st.byTime {
			if o.Index == 0 && o.Concentrations.Empty() {
				continue
			}
			hours = append(hours, *o)
		}
		slices.SortFunc(hours, func(a, b airquality.Observation) int { return a.Time.Compare(b.Time) })
		out = append(out, airquality.StationObservations{Station: st.station, Observations: hours})
	}
	return out, nil
}

// ParseAirQualityForecast parses a SILAM point timevaluepair response into
// hours, oldest first. Hours the model run does not cover are dropped.
func ParseAirQualityForecast(data []byte) ([]airquality.Hour, error) {
	var fc featureCollection
	if err := xml.Unmarshal(data, &fc); err != nil {
		return nil, fmt.Errorf("unmarshal WFS air quality forecast: %w", err)
	}

	byTime := make(map[time.Time]*airquality.Hour)
	for _, m := range fc.Members {
		param := strings.ToUpper(extractParam(m.Observation.ObservedProperty.Href))
		for _, pt := range m.Observation.Result.TimeSeries.Points {
			t, err := time.Parse(time.RFC3339, pt.TVP.Time)
			if err != nil {
				continue
			}
			val := parseFloat(pt.TVP.Value)
			if val == nil {
				continue
			}
			t = t.UTC()
			h, ok := byTime[t]
			if !ok {
				h = &airquality.Hour{Time: t}
				byTime[t] = h
			}
			setConcentration(&h.Concentrations, strings.TrimSuffix(param, "CONCENTRATION"), val)
		}
	}

	out := make([]airquality.Hour, 0, len(byTime))
	for _, h := range byTime {
		if !h.Concentrations.Empty() {
			out = append(out, *h)
		}
	}
	slices.SortFunc(out, func(a, b airquality.Hour) int { return a.Time.Compare(b.Time) })
	return out, nil
}

func setConcentration(c *airquality.Concentrations, pollutant string, val *float64) {
	if *val < 0 {
		zero := 0.0
		val = &zero
	}
	switch pollutant {
	case "PM25":
		c.PM25 = val
	case "PM10":
		c.PM10 = val
	case "NO2":
		c.NO2 = val
	case "O3":
		c.O3 = val
	case "SO2":
		c.SO2 = val
	}
}
