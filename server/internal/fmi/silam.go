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
	silamGridQuery = "fmi::forecast::silam::airquality::surface::grid"
	silamProducer  = "silamaq_europe_surface"
	silamBBox      = "19,59,32,71"
	// maxSILAMBody bounds one pollutant of a whole run over silamBBox, about
	// 8 MB.
	maxSILAMBody = 32 << 20
)

var silamParameters = []struct {
	pollutant airquality.Pollutant
	param     string
}{
	{airquality.PM25, "PM25Concentration"},
	{airquality.PM10, "PM10Concentration"},
	{airquality.NO2, "NO2Concentration"},
	{airquality.O3, "O3Concentration"},
	{airquality.SO2, "SO2Concentration"},
}

// FetchAirQualityRuns lists the SILAM runs FMI offers as grids, oldest first.
func (c *Client) FetchAirQualityRuns(ctx context.Context) ([]airquality.RunInfo, error) {
	params := url.Values{
		"service":        {"WFS"},
		"version":        {"2.0.0"},
		"request":        {"getFeature"},
		"storedquery_id": {silamGridQuery},
		"parameters":     {silamParameters[0].param},
		"bbox":           {silamBBox},
	}
	data, err := c.fetchWithRetry(ctx, params)
	if err != nil {
		return nil, fmt.Errorf("fetch air quality runs: %w", err)
	}
	return ParseAirQualityRuns(data)
}

type gridSeriesCollection struct {
	Members []struct {
		Observation struct {
			ResultTime string `xml:"resultTime>TimeInstant>timePosition"`
			ValidBegin string `xml:"validTime>TimePeriod>beginPosition"`
			ValidEnd   string `xml:"validTime>TimePeriod>endPosition"`
		} `xml:"GridSeriesObservation"`
	} `xml:"member"`
}

// ParseAirQualityRuns reads the runs a SILAM grid query lists, oldest first,
// each once.
func ParseAirQualityRuns(data []byte) ([]airquality.RunInfo, error) {
	var fc gridSeriesCollection
	if err := xml.Unmarshal(data, &fc); err != nil {
		return nil, fmt.Errorf("unmarshal WFS air quality runs: %w", err)
	}
	var out []airquality.RunInfo
	for _, m := range fc.Members {
		o := m.Observation
		origin, err1 := time.Parse(time.RFC3339, strings.TrimSpace(o.ResultTime))
		start, err2 := time.Parse(time.RFC3339, strings.TrimSpace(o.ValidBegin))
		end, err3 := time.Parse(time.RFC3339, strings.TrimSpace(o.ValidEnd))
		if err1 != nil || err2 != nil || err3 != nil || end.Before(start) {
			continue
		}
		run := airquality.RunInfo{Origin: origin.UTC(), Start: start.UTC(), End: end.UTC()}
		if !slices.ContainsFunc(out, func(r airquality.RunInfo) bool { return r.Origin.Equal(run.Origin) }) {
			out = append(out, run)
		}
	}
	slices.SortFunc(out, func(a, b airquality.RunInfo) int { return a.Origin.Compare(b.Origin) })
	return out, nil
}

// FetchAirQualityRun downloads the hours from start to end of a SILAM run
// over Finland, one pollutant at a time.
func (c *Client) FetchAirQualityRun(ctx context.Context, run airquality.RunInfo, start, end time.Time) (*airquality.ModelRun, error) {
	var out *airquality.ModelRun
	for _, p := range silamParameters {
		q := url.Values{
			"producer":   {silamProducer},
			"param":      {p.param},
			"bbox":       {silamBBox},
			"levels":     {"0"},
			"origintime": {run.Origin.UTC().Format(time.RFC3339)},
			"starttime":  {start.UTC().Format(time.RFC3339)},
			"endtime":    {end.UTC().Format(time.RFC3339)},
			"format":     {"netcdf"},
			"projection": {"EPSG:4326"},
		}
		var data []byte
		err := Retry(ctx, func() (err error) {
			data, err = c.getBody(ctx, "FMI download", c.downloadURL+"?"+q.Encode(), maxSILAMBody)
			return err
		})
		if err != nil {
			return nil, fmt.Errorf("fetch air quality run %s: %w", p.param, err)
		}
		field, err := ParseSILAMField(data)
		if err != nil {
			return nil, fmt.Errorf("parse air quality run %s: %w", p.param, err)
		}
		if out == nil {
			out = &field.ModelRun
			out.Origin = run.Origin
			out.Fields = map[airquality.Pollutant][]float32{}
		} else if field.Rows != out.Rows || field.Cols != out.Cols || !slices.Equal(field.Times, out.Times) {
			return nil, fmt.Errorf("air quality run %s: grid differs from %s", p.param, silamParameters[0].param)
		}
		out.Fields[p.pollutant] = field.Values
	}
	return out, nil
}

// SILAMField is one pollutant of a SILAM download: the grid with Fields left
// empty, and the values in the layout ModelRun.Fields uses.
type SILAMField struct {
	airquality.ModelRun
	Values []float32
}

// ParseSILAMField reads a SILAM NetCDF download of one pollutant.
func ParseSILAMField(data []byte) (*SILAMField, error) {
	f, err := readNetCDF(data)
	if err != nil {
		return nil, err
	}
	var field *ncVar
	for i := range f.vars {
		if len(f.vars[i].dims) == 3 && f.vars[i].typ == ncFloat {
			field = &f.vars[i]
			break
		}
	}
	if field == nil {
		return nil, fmt.Errorf("netcdf: no time/lat/lon field")
	}
	timeVar := f.variable(f.dimName(field, 0))
	latVar, lonVar := f.variable(f.dimName(field, 1)), f.variable(f.dimName(field, 2))
	if timeVar == nil || latVar == nil || lonVar == nil {
		return nil, fmt.Errorf("netcdf: %s lacks coordinate variables", field.name)
	}
	times, err := ncTimes(f, timeVar)
	if err != nil {
		return nil, err
	}
	lats, err := f.values(latVar)
	if err != nil {
		return nil, err
	}
	lons, err := f.values(lonVar)
	if err != nil {
		return nil, err
	}
	if len(lats) < 2 || len(lons) < 2 {
		return nil, fmt.Errorf("netcdf: grid of %d×%d cells is too small", len(lats), len(lons))
	}
	values, err := f.float32s(field)
	if err != nil {
		return nil, err
	}

	rows, cols := len(lats), len(lons)
	if lats[0] > lats[rows-1] {
		flipRows(values, len(times), rows, cols)
		slices.Reverse(lats)
	}
	return &SILAMField{
		ModelRun: airquality.ModelRun{
			Times:  times,
			Rows:   rows,
			Cols:   cols,
			MinLat: roundCoord(lats[0]),
			MaxLat: roundCoord(lats[rows-1]),
			MinLon: roundCoord(lons[0]),
			MaxLon: roundCoord(lons[cols-1]),
		},
		Values: values,
	}, nil
}

// roundCoord drops the float32 noise of the file's coordinates.
func roundCoord(v float64) float64 {
	return math.Round(v*1e4) / 1e4
}

func flipRows(values []float32, hours, rows, cols int) {
	for h := range hours {
		hour := values[h*rows*cols : (h+1)*rows*cols]
		for r := range rows / 2 {
			a, b := hour[r*cols:(r+1)*cols], hour[(rows-1-r)*cols:(rows-r)*cols]
			for c := range cols {
				a[c], b[c] = b[c], a[c]
			}
		}
	}
}

// ncTimes reads a CF time coordinate in hours since a base time.
func ncTimes(f *ncFile, v *ncVar) ([]time.Time, error) {
	units := v.attrs["units"].text
	base, ok := strings.CutPrefix(units, "hours since ")
	if !ok {
		return nil, fmt.Errorf("netcdf: time units %q are not hours", units)
	}
	t0, err := time.Parse(time.DateTime, strings.TrimSpace(base))
	if err != nil {
		return nil, fmt.Errorf("netcdf: time units %q: %w", units, err)
	}
	hours, err := f.values(v)
	if err != nil {
		return nil, err
	}
	out := make([]time.Time, len(hours))
	for i, h := range hours {
		out[i] = t0.Add(time.Duration(h * float64(time.Hour))).UTC()
	}
	return out, nil
}
