// Package warnings models the weather warnings FMI issues as CAP alerts.
package warnings

import (
	"cmp"
	"fmt"
	"slices"
	"sync"
	"time"
)

// Severity is FMI's warning color.
type Severity int

const (
	Yellow Severity = iota + 1
	Orange
	Red
)

func (s Severity) String() string {
	switch s {
	case Yellow:
		return "yellow"
	case Orange:
		return "orange"
	case Red:
		return "red"
	}
	return fmt.Sprintf("severity(%d)", int(s))
}

func (s Severity) MarshalText() ([]byte, error) {
	return []byte(s.String()), nil
}

// ParseSeverity reads a CAP color parameter; green and unknown colors are
// not warnings.
func ParseSeverity(color string) (Severity, bool) {
	switch color {
	case "yellow":
		return Yellow, true
	case "orange":
		return Orange, true
	case "red":
		return Red, true
	}
	return 0, false
}

// Languages FMI writes every warning in.
const (
	Finnish = "fi"
	Swedish = "sv"
	English = "en"
)

// Text is the human-readable part of a warning in one language.
type Text struct {
	Event       string `json:"event"`
	Headline    string `json:"headline"`
	Description string `json:"description"`
	Impacts     string `json:"impacts,omitempty"`
}

// Parameters are the numbers FMI attaches to a warning; which ones are set
// depends on the event.
type Parameters struct {
	Probability         *float64 `json:"probability,omitempty"`
	WindSpeed           *float64 `json:"wind_speed,omitempty"`
	WindDirection       *float64 `json:"wind_direction,omitempty"`
	Precipitation       *float64 `json:"precipitation,omitempty"`
	PrecipitationPeriod string   `json:"precipitation_period,omitempty"`
	Temperature         *float64 `json:"temperature,omitempty"`
	WaveHeight          *float64 `json:"wave_height,omitempty"`
	UVIndex             *float64 `json:"uv_index,omitempty"`
	Causes              []string `json:"causes,omitempty"`
}

// Area is one named area of a warning. Each polygon is a closed ring of
// lat, lon pairs laid out flat.
type Area struct {
	Names       map[string]string
	GeocodeKind string
	Geocode     string
	Polygons    [][]float64
}

// Alert is one warning: an event of some severity over a set of areas from
// Onset to Expires. Event is FMI's event code, such as "seaWind".
type Alert struct {
	ID         string
	RootID     string
	References []string
	Event      string
	Severity   Severity
	Sent       time.Time
	Onset      time.Time
	Expires    time.Time
	Parameters Parameters
	Texts      map[string]Text
	Areas      []Area
}

var marineEvents = map[string]bool{
	"seaIcing":        true,
	"seaThunderstorm": true,
	"seaWaterHeight":  true,
	"seaWaveHeight":   true,
	"seaWind":         true,
}

// Marine reports whether the warning is for sea areas.
func (a Alert) Marine() bool {
	return marineEvents[a.Event]
}

// Text returns the warning's text in lang, falling back to English and then
// to any language it has.
func (a Alert) Text(lang string) Text {
	if t, ok := a.Texts[lang]; ok {
		return t
	}
	if t, ok := a.Texts[English]; ok {
		return t
	}
	for _, l := range []string{Finnish, Swedish} {
		if t, ok := a.Texts[l]; ok {
			return t
		}
	}
	return Text{}
}

// Name returns the area's name in lang, falling back to English and then
// Finnish.
func (a Area) Name(lang string) string {
	return localized(a.Names, lang)
}

func localized(names map[string]string, lang string) string {
	for _, l := range []string{lang, English, Finnish, Swedish} {
		if n := names[l]; n != "" {
			return n
		}
	}
	return ""
}

// PlaceWarning is a warning that applies to one place, with the names of the
// area that put it there.
type PlaceWarning struct {
	Alert
	AreaNames map[string]string
}

// AreaName returns the matched area's name in lang.
func (p PlaceWarning) AreaName(lang string) string {
	return localized(p.AreaNames, lang)
}

// Compare orders warnings for display: land before marine, the more severe
// first, then by onset.
func Compare(a, b Alert) int {
	if a.Marine() != b.Marine() {
		if a.Marine() {
			return 1
		}
		return -1
	}
	return cmp.Or(
		cmp.Compare(b.Severity, a.Severity),
		a.Onset.Compare(b.Onset),
		cmp.Compare(a.RootID, b.RootID),
		cmp.Compare(a.ID, b.ID),
	)
}

// SortPlace orders the warnings of a place for display.
func SortPlace(list []PlaceWarning) {
	slices.SortFunc(list, func(a, b PlaceWarning) int { return Compare(a.Alert, b.Alert) })
}

// AssignRoots sets each alert's RootID, the identifier a warning keeps while
// FMI reissues it. known maps the identifiers seen so far to their roots; an
// alert that is one of them, or references one, continues that warning, any
// other starts a new one under its own identifier.
func AssignRoots(alerts []Alert, known map[string]string) {
	for i := range alerts {
		if root, ok := known[alerts[i].ID]; ok {
			alerts[i].RootID = root
			continue
		}
		alerts[i].RootID = alerts[i].ID
		for _, ref := range alerts[i].References {
			if root, ok := known[ref]; ok {
				alerts[i].RootID = root
				break
			}
		}
	}
}

// Feed records how current the stored warnings are, for readers on other
// goroutines.
type Feed struct {
	mu      sync.RWMutex
	updated time.Time
	checked time.Time
}

// Set records a newly stored feed: when FMI published it and when it was
// fetched.
func (f *Feed) Set(updated, checked time.Time) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.updated = updated
	f.checked = checked
}

// SetChecked records that FMI confirmed the stored feed is still current.
func (f *Feed) SetChecked(checked time.Time) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.checked = checked
}

// Updated is when FMI published the stored feed; zero before the first fetch.
func (f *Feed) Updated() time.Time {
	f.mu.RLock()
	defer f.mu.RUnlock()
	return f.updated
}

// CheckedAt is when the feed was last fetched or confirmed unchanged; zero
// before the first fetch.
func (f *Feed) CheckedAt() time.Time {
	f.mu.RLock()
	defer f.mu.RUnlock()
	return f.checked
}
