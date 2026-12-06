package aurora

import "math"

// Level is a step on Yr's aurora activity scale.
type Level int

const (
	None Level = iota
	Low
	Medium
	High
	VeryHigh
)

func (l Level) String() string {
	switch l {
	case Low:
		return "low"
	case Medium:
		return "medium"
	case High:
		return "high"
	case VeryHigh:
		return "very_high"
	}
	return "none"
}

func (l Level) MarshalText() ([]byte, error) {
	return []byte(l.String()), nil
}

// ParseLevel reads a level as String writes it.
func ParseLevel(s string) (Level, bool) {
	for l := None; l <= VeryHigh; l++ {
		if l.String() == s {
			return l, true
		}
	}
	return None, false
}

func clampLevel(l Level) Level {
	return min(max(l, None), VeryHigh)
}

// RLevel rates an R-index against a station's thresholds, given as R/Lower
// and R/Upper: half the lower threshold is low, the lower threshold medium,
// the upper high and twice the upper very high.
func RLevel(lowerRatio, upperRatio float64) Level {
	switch {
	case upperRatio >= 2:
		return VeryHigh
	case upperRatio >= 1:
		return High
	case lowerRatio >= 1:
		return Medium
	case lowerRatio >= 0.5:
		return Low
	}
	return None
}

// OvationLevel rates an OVATION aurora probability, percent, on Yr's scale,
// with values under 5% as none.
func OvationLevel(pct float64) Level {
	switch {
	case pct >= 80:
		return VeryHigh
	case pct >= 60:
		return High
	case pct >= 30:
		return Medium
	case pct >= 5:
		return Low
	}
	return None
}

// KpLevel rates a Kp value by how far it exceeds the place's threshold, as
// Yr does.
func KpLevel(kp float64, threshold int) Level {
	over := int(math.Round(kp)) - threshold
	switch {
	case over >= 8:
		return VeryHigh
	case over >= 6:
		return High
	case over >= 3:
		return Medium
	case over >= 1:
		return Low
	}
	return None
}

// Sky is what stands between the aurora and an observer.
type Sky struct {
	// SunElevation is degrees above the horizon.
	SunElevation float64
	// CloudCover is percent of the sky that hides the aurora; nil when
	// unknown.
	CloudCover *float64
}

// Dark reports whether the sky is dark enough for aurora at all: the sun at
// least 6° below the horizon.
func (s Sky) Dark() bool {
	return s.SunElevation < -6
}

// Darkness is how much of the aurora the sky lets through, 0 to 1: none
// with the sun above −6°, rising through nautical twilight to all of it
// from −12° down.
func (s Sky) Darkness() float64 {
	return min(max((-6-s.SunElevation)/6, 0), 1)
}

// Chance is the activity level as seen under the sky. Daylight, civil
// twilight and overcast hide the aurora; nautical twilight and broken cloud
// each take one step off.
func (s Sky) Chance(activity Level) Level {
	if !s.Dark() {
		return None
	}
	l := activity
	if s.SunElevation >= -12 {
		l--
	}
	if s.CloudCover != nil {
		switch {
		case *s.CloudCover >= 90:
			return None
		case *s.CloudCover >= 60:
			l--
		}
	}
	return clampLevel(l)
}
