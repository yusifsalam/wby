// Package airquality holds FMI's air quality index and the station and model
// values it is computed from.
package airquality

import "time"

// Level is FMI's hourly air quality index, 1 (good) to 5 (very poor).
type Level int

const (
	Good Level = iota + 1
	Satisfactory
	Fair
	Poor
	VeryPoor
)

func (l Level) String() string {
	switch l {
	case Good:
		return "good"
	case Satisfactory:
		return "satisfactory"
	case Fair:
		return "fair"
	case Poor:
		return "poor"
	case VeryPoor:
		return "very_poor"
	}
	return ""
}

// Valid reports whether l is one of the five index levels.
func (l Level) Valid() bool {
	return l >= Good && l <= VeryPoor
}

type Pollutant string

const (
	PM25 Pollutant = "pm25"
	PM10 Pollutant = "pm10"
	NO2  Pollutant = "no2"
	O3   Pollutant = "o3"
	SO2  Pollutant = "so2"
)

// bounds are FMI's hourly limits in µg/m³: a concentration above the n-th
// bound is at least level n+2.
var bounds = []struct {
	pollutant Pollutant
	limits    [4]float64
}{
	{PM25, [4]float64{10, 25, 50, 75}},
	{PM10, [4]float64{20, 50, 100, 200}},
	{NO2, [4]float64{40, 70, 150, 200}},
	{O3, [4]float64{60, 100, 140, 180}},
	{SO2, [4]float64{20, 80, 250, 350}},
}

// Concentrations are hourly mean concentrations in µg/m³; nil where not
// measured.
type Concentrations struct {
	PM25 *float64
	PM10 *float64
	NO2  *float64
	O3   *float64
	SO2  *float64
}

func (c Concentrations) value(p Pollutant) *float64 {
	switch p {
	case PM25:
		return c.PM25
	case PM10:
		return c.PM10
	case NO2:
		return c.NO2
	case O3:
		return c.O3
	case SO2:
		return c.SO2
	}
	return nil
}

// Empty reports whether no pollutant has a value.
func (c Concentrations) Empty() bool {
	return c.PM25 == nil && c.PM10 == nil && c.NO2 == nil && c.O3 == nil && c.SO2 == nil
}

// SubIndex is the level of one pollutant at the given concentration.
func SubIndex(p Pollutant, value float64) Level {
	for _, b := range bounds {
		if b.pollutant != p {
			continue
		}
		level := Good
		for _, limit := range b.limits {
			if value > limit {
				level++
			}
		}
		return level
	}
	return 0
}

// Index is the highest sub-index of the concentrations and the pollutant
// behind it; zero and "" when nothing is measured.
func (c Concentrations) Index() (Level, Pollutant) {
	var level Level
	var dominant Pollutant
	for _, b := range bounds {
		v := c.value(b.pollutant)
		if v == nil {
			continue
		}
		if sub := SubIndex(b.pollutant, *v); sub > level {
			level, dominant = sub, b.pollutant
		}
	}
	return level, dominant
}

// Dominant names the pollutant whose sub-index equals a published index; ""
// when none does.
func (c Concentrations) Dominant(index Level) Pollutant {
	for _, b := range bounds {
		if v := c.value(b.pollutant); v != nil && SubIndex(b.pollutant, *v) == index {
			return b.pollutant
		}
	}
	return ""
}

type Station struct {
	FMISID int
	Name   string
	Lat    float64
	Lon    float64
}

// Observation is one station hour as FMI published it. Index is zero when
// FMI gave none.
type Observation struct {
	Time  time.Time
	Index Level
	Concentrations
}

// StationObservations are the observed hours of one station, oldest first.
type StationObservations struct {
	Station      Station
	Observations []Observation
}

// NearStation is a station near a place with its newest indexed hour.
type NearStation struct {
	Station
	DistanceKm float64
	Observation
}

// Hour is one modeled hour.
type Hour struct {
	Time time.Time
	Concentrations
}
