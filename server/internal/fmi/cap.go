package fmi

import (
	"context"
	"encoding/xml"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"wby/internal/warnings"
)

const (
	maxCAPBody = 8 << 20
	// capProfile prefixes the valueName of the eventCode that carries FMI's
	// own event code, whatever the profile version.
	capProfile = "profile:cap:https://alerts.fmi.fi/cap/profile/"
)

// CAPFeed is FMI's warning feed: every warning in force or coming in the
// next days, as of Updated.
type CAPFeed struct {
	Updated time.Time
	Alerts  []warnings.Alert
	// Skipped counts entries left out as unreadable.
	Skipped int
}

// CAPClient fetches FMI's keyless CAP warning feed.
type CAPClient struct {
	url        string
	httpClient *http.Client
}

func NewCAPClient(feedURL string) *CAPClient {
	return &CAPClient{url: feedURL, httpClient: &http.Client{Timeout: 30 * time.Second}}
}

// FetchWarnings downloads the feed. Given the ETag of an earlier fetch, it
// returns a nil feed when FMI says nothing has changed since.
func (c *CAPClient) FetchWarnings(ctx context.Context, etag string) (*CAPFeed, string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.url, nil)
	if err != nil {
		return nil, "", fmt.Errorf("build warnings request: %w", err)
	}
	if etag != "" {
		req.Header.Set("If-None-Match", etag)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return nil, "", fmt.Errorf("fetch warnings: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotModified {
		return nil, etag, nil
	}
	if resp.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, errorBodyLimit))
		return nil, "", &StatusError{Service: "FMI warnings", Code: resp.StatusCode, Body: string(body)}
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxCAPBody+1))
	if err != nil {
		return nil, "", fmt.Errorf("read warnings response: %w", err)
	}
	if len(data) > maxCAPBody {
		return nil, "", fmt.Errorf("warnings response exceeds %d bytes", maxCAPBody)
	}
	feed, err := ParseCAPFeed(data)
	if err != nil {
		return nil, "", err
	}
	return feed, resp.Header.Get("ETag"), nil
}

type capFeedXML struct {
	XMLName xml.Name `xml:"feed"`
	Updated string   `xml:"updated"`
	Entries []struct {
		Alert *capAlertXML `xml:"content>alert"`
	} `xml:"entry"`
}

type capAlertXML struct {
	Identifier string       `xml:"identifier"`
	Sent       string       `xml:"sent"`
	Status     string       `xml:"status"`
	MsgType    string       `xml:"msgType"`
	References string       `xml:"references"`
	Infos      []capInfoXML `xml:"info"`
}

type capInfoXML struct {
	Language    string        `xml:"language"`
	Event       string        `xml:"event"`
	Severity    string        `xml:"severity"`
	EventCodes  []capValueXML `xml:"eventCode"`
	Onset       string        `xml:"onset"`
	Expires     string        `xml:"expires"`
	Headline    string        `xml:"headline"`
	Description string        `xml:"description"`
	Parameters  []capValueXML `xml:"parameter"`
	Areas       []capAreaXML  `xml:"area"`
}

type capValueXML struct {
	Name  string `xml:"valueName"`
	Value string `xml:"value"`
}

type capAreaXML struct {
	Desc     string        `xml:"areaDesc"`
	Polygons []string      `xml:"polygon"`
	Geocodes []capValueXML `xml:"geocode"`
}

// ParseCAPFeed reads FMI's Atom feed of CAP alerts. Tests, cancellations and
// green alerts are not warnings and are left out; an entry that cannot be
// read is skipped and counted.
func ParseCAPFeed(data []byte) (*CAPFeed, error) {
	var doc capFeedXML
	if err := xml.Unmarshal(data, &doc); err != nil {
		return nil, fmt.Errorf("parse warnings feed: %w", err)
	}
	updated, err := time.Parse(time.RFC3339, strings.TrimSpace(doc.Updated))
	if err != nil {
		return nil, fmt.Errorf("parse warnings feed: updated %q: %w", doc.Updated, err)
	}
	feed := &CAPFeed{Updated: updated}
	for _, entry := range doc.Entries {
		a := entry.Alert
		if a == nil {
			feed.Skipped++
			continue
		}
		if strings.TrimSpace(a.Status) != "Actual" || strings.TrimSpace(a.MsgType) == "Cancel" {
			continue
		}
		alert, ok, err := capAlert(a)
		if err != nil {
			feed.Skipped++
			continue
		}
		if ok {
			feed.Alerts = append(feed.Alerts, alert)
		}
	}
	return feed, nil
}

// capAlert converts one alert; ok is false for a green one.
func capAlert(a *capAlertXML) (warnings.Alert, bool, error) {
	id := strings.TrimSpace(a.Identifier)
	if id == "" || len(a.Infos) == 0 {
		return warnings.Alert{}, false, fmt.Errorf("alert %q has no identifier or info", id)
	}
	first := a.Infos[0]
	alert := warnings.Alert{
		ID:    id,
		Event: capEventCode(first.EventCodes),
		Texts: map[string]warnings.Text{},
	}
	var err error
	if alert.Sent, err = capTime(a.Sent); err != nil {
		return warnings.Alert{}, false, err
	}
	if alert.Onset, err = capTime(first.Onset); err != nil {
		return warnings.Alert{}, false, err
	}
	if alert.Expires, err = capTime(first.Expires); err != nil {
		return warnings.Alert{}, false, err
	}
	for _, ref := range strings.Fields(a.References) {
		if parts := strings.Split(ref, ","); len(parts) == 3 {
			alert.References = append(alert.References, parts[1])
		}
	}

	color := ""
	for _, p := range first.Parameters {
		name, value := strings.TrimSpace(p.Name), strings.TrimSpace(p.Value)
		switch name {
		case "color":
			color = value
		case "probability":
			alert.Parameters.Probability = capNumber(value)
		case "windIntensity":
			alert.Parameters.WindSpeed = capNumber(value)
		case "windDirection":
			alert.Parameters.WindDirection = capNumber(value)
		case "precipitation":
			alert.Parameters.Precipitation = capNumber(value)
		case "precipitationUom":
			switch value {
			case "mm/h":
				alert.Parameters.PrecipitationPeriod = "hour"
			case "mm/d":
				alert.Parameters.PrecipitationPeriod = "day"
			}
		case "temperature":
			alert.Parameters.Temperature = capNumber(value)
		case "waveHeight":
			alert.Parameters.WaveHeight = capNumber(value)
		case "uvIndex":
			alert.Parameters.UVIndex = capNumber(value)
		case "eventCause":
			alert.Parameters.Causes = strings.Fields(value)
		}
	}
	if color == "" {
		color = capSeverityColor(first.Severity)
	}
	severity, ok := warnings.ParseSeverity(color)
	if !ok {
		if color == "green" {
			return warnings.Alert{}, false, nil
		}
		return warnings.Alert{}, false, fmt.Errorf("alert %s: unknown color %q", id, color)
	}
	alert.Severity = severity

	index := map[string]int{}
	for _, area := range first.Areas {
		var rings [][]float64
		for _, raw := range area.Polygons {
			if ring, ok := capPolygon(raw); ok {
				rings = append(rings, ring)
			}
		}
		if len(rings) == 0 {
			continue
		}
		out := warnings.Area{Names: map[string]string{}, Polygons: rings}
		if len(area.Geocodes) > 0 {
			out.GeocodeKind = strings.TrimSpace(area.Geocodes[0].Name)
			out.Geocode = strings.TrimSpace(area.Geocodes[0].Value)
		}
		index[capAreaKey(area)] = len(alert.Areas)
		alert.Areas = append(alert.Areas, out)
	}
	if len(alert.Areas) == 0 {
		return warnings.Alert{}, false, fmt.Errorf("alert %s has no area", id)
	}

	for _, info := range a.Infos {
		lang, ok := capLanguage(info.Language)
		if !ok {
			continue
		}
		text := warnings.Text{
			Event:       strings.TrimSpace(info.Event),
			Headline:    strings.TrimSpace(info.Headline),
			Description: strings.TrimSpace(info.Description),
		}
		for _, p := range info.Parameters {
			if strings.TrimSpace(p.Name) == "typicalImpacts" {
				text.Impacts = strings.TrimSpace(p.Value)
			}
		}
		alert.Texts[lang] = text
		for _, area := range info.Areas {
			if i, ok := index[capAreaKey(area)]; ok {
				alert.Areas[i].Names[lang] = strings.TrimSpace(area.Desc)
			}
		}
	}
	return alert, true, nil
}

// capAreaKey identifies an area across the languages of one alert, which
// repeat its polygons under a translated name.
func capAreaKey(a capAreaXML) string {
	return strings.Join(a.Polygons, "|")
}

func capEventCode(codes []capValueXML) string {
	for _, c := range codes {
		if strings.HasPrefix(strings.TrimSpace(c.Name), capProfile) {
			return strings.TrimSpace(c.Value)
		}
	}
	if len(codes) == 1 {
		return strings.TrimSpace(codes[0].Value)
	}
	return ""
}

func capLanguage(tag string) (string, bool) {
	switch strings.TrimSpace(tag) {
	case "fi-FI":
		return warnings.Finnish, true
	case "sv-FI":
		return warnings.Swedish, true
	case "en-GB":
		return warnings.English, true
	}
	return "", false
}

func capSeverityColor(severity string) string {
	switch strings.TrimSpace(severity) {
	case "Minor":
		return "green"
	case "Moderate":
		return "yellow"
	case "Severe":
		return "orange"
	case "Extreme":
		return "red"
	}
	return ""
}

func capTime(raw string) (time.Time, error) {
	t, err := time.Parse(time.RFC3339, strings.TrimSpace(raw))
	if err != nil {
		return time.Time{}, fmt.Errorf("parse CAP time %q: %w", raw, err)
	}
	return t, nil
}

func capNumber(raw string) *float64 {
	v, err := strconv.ParseFloat(raw, 64)
	if err != nil || v != v {
		return nil
	}
	return &v
}

// capPolygon reads a CAP polygon, "lat,lon lat,lon ...", into a closed ring
// of flat lat, lon pairs.
func capPolygon(raw string) ([]float64, bool) {
	points := strings.Fields(raw)
	ring := make([]float64, 0, 2*len(points)+2)
	for _, p := range points {
		latRaw, lonRaw, ok := strings.Cut(p, ",")
		if !ok {
			return nil, false
		}
		lat, err1 := strconv.ParseFloat(latRaw, 64)
		lon, err2 := strconv.ParseFloat(lonRaw, 64)
		if err1 != nil || err2 != nil || !(lat >= -90 && lat <= 90) || !(lon >= -180 && lon <= 180) {
			return nil, false
		}
		ring = append(ring, lat, lon)
	}
	n := len(ring)
	if n >= 4 && (ring[0] != ring[n-2] || ring[1] != ring[n-1]) {
		ring = append(ring, ring[0], ring[1])
	}
	if len(ring) < 8 {
		return nil, false
	}
	return ring, true
}
