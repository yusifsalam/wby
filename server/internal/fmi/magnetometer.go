package fmi

import (
	"bytes"
	"context"
	"encoding/xml"
	"fmt"
	"io"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// MagnetometerValue is one 10-second average of one field component at one
// magnetometer station.
type MagnetometerValue struct {
	Lat, Lon  float64
	Time      time.Time
	Component byte // 'X', 'Y' or 'Z'
	Value     float64
}

// magnetometerBBox covers FMI's magnetometer stations from Tartu to Kevo.
const magnetometerBBox = "19,57,32,71"

// FetchMagnetometer returns the 10-second field components of every
// magnetometer station from start up to end. Missing values are left out.
func (c *Client) FetchMagnetometer(ctx context.Context, start, end time.Time) ([]MagnetometerValue, error) {
	params := url.Values{
		"service":        {"WFS"},
		"version":        {"2.0.0"},
		"request":        {"getFeature"},
		"storedquery_id": {"fmi::observations::magnetometer::simple"},
		"bbox":           {magnetometerBBox},
		"parameters":     {"MAGNX_PT10S_AVG,MAGNY_PT10S_AVG,MAGNZ_PT10S_AVG"},
		"starttime":      {start.UTC().Format(time.RFC3339)},
		"endtime":        {end.UTC().Format(time.RFC3339)},
	}
	data, err := c.fetchWithRetry(ctx, params)
	if err != nil {
		return nil, fmt.Errorf("fetch magnetometer: %w", err)
	}
	return ParseMagnetometer(data)
}

// ParseMagnetometer reads a magnetometer simple-feature response.
func ParseMagnetometer(data []byte) ([]MagnetometerValue, error) {
	dec := xml.NewDecoder(bytes.NewReader(data))
	var out []MagnetometerValue
	for {
		tok, err := dec.Token()
		if err == io.EOF {
			return out, nil
		}
		if err != nil {
			return nil, fmt.Errorf("parse magnetometer: %w", err)
		}
		start, ok := tok.(xml.StartElement)
		if !ok || start.Name.Local != "BsWfsElement" {
			continue
		}
		var el struct {
			Pos   string `xml:"Location>Point>pos"`
			Time  string `xml:"Time"`
			Param string `xml:"ParameterName"`
			Value string `xml:"ParameterValue"`
		}
		if err := dec.DecodeElement(&el, &start); err != nil {
			return nil, fmt.Errorf("parse magnetometer: %w", err)
		}
		if v, ok := magnetometerValue(el.Pos, el.Time, el.Param, el.Value); ok {
			out = append(out, v)
		}
	}
}

func magnetometerValue(pos, ts, param, raw string) (MagnetometerValue, bool) {
	if len(param) < 5 || !strings.HasPrefix(param, "MAGN") || !strings.HasSuffix(param, "_PT10S_AVG") {
		return MagnetometerValue{}, false
	}
	value := parseFloat(raw)
	if value == nil {
		return MagnetometerValue{}, false
	}
	coords := strings.Fields(pos)
	if len(coords) != 2 {
		return MagnetometerValue{}, false
	}
	lat, err1 := strconv.ParseFloat(coords[0], 64)
	lon, err2 := strconv.ParseFloat(coords[1], 64)
	t, err3 := time.Parse(time.RFC3339, ts)
	if err1 != nil || err2 != nil || err3 != nil {
		return MagnetometerValue{}, false
	}
	return MagnetometerValue{Lat: lat, Lon: lon, Time: t, Component: param[4], Value: *value}, true
}
