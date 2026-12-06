package push

import (
	"math"
	"strconv"
	"time"

	"wby/internal/weather"
)

const (
	// wetThreshold is the rain rate, mm/h, from which a nowcast step counts
	// as rain; the same as the app's next-hour summary.
	wetThreshold = 0.1
	// rainLead is how far ahead a start or stop is announced.
	rainLead = 30 * time.Minute
	// rainDrySteps is how many dry nowcast steps must follow a stop.
	rainDrySteps = 6
	// rainCooldown is the least time between two notifications of the same
	// kind for a place.
	rainCooldown = 2 * time.Hour
)

type rainChangeKind int

const (
	rainNone rainChangeKind = iota
	rainStarting
	rainStopping
)

// rainChange is what the nowcast expects at a place within rainLead.
type rainChange struct {
	Kind rainChangeKind
	// In is how long until the change.
	In time.Duration
	// Peak is the highest rate once the rain has started, mm/h.
	Peak float64
}

func wet(s weather.NowcastStep) bool {
	return s.Rate != nil && *s.Rate >= wetThreshold
}

// nowcastChange reads a place's nowcast for rain about to start where it is
// dry, or about to stop where it rains. A start must last two steps; a stop
// must stay dry through the rest of the nowcast.
func nowcastChange(p *weather.PrecipitationNowcastPoint, now time.Time) rainChange {
	current := -1
	for i, s := range p.Steps {
		if !s.Time.After(now) {
			current = i
		}
	}
	if current < 0 || p.Steps[current].Rate == nil {
		return rainChange{}
	}
	future := p.Steps[current+1:]

	if !wet(p.Steps[current]) {
		for i, s := range future {
			if s.Time.Sub(now) > rainLead || i+1 >= len(future) {
				break
			}
			if !wet(s) || !wet(future[i+1]) {
				continue
			}
			change := rainChange{Kind: rainStarting, In: s.Time.Sub(now)}
			for _, later := range future[i:] {
				if later.Rate != nil {
					change.Peak = math.Max(change.Peak, *later.Rate)
				}
			}
			return change
		}
		return rainChange{}
	}

	for i, s := range future {
		if s.Time.Sub(now) > rainLead || len(future)-i < rainDrySteps {
			break
		}
		if wet(s) {
			continue
		}
		dry := true
		for _, later := range future[i:] {
			if later.Rate == nil || wet(later) {
				dry = false
				break
			}
		}
		if dry {
			return rainChange{Kind: rainStopping, In: s.Time.Sub(now)}
		}
	}
	return rainChange{}
}

// minutesText rounds a wait to five minutes, five at least.
func minutesText(d time.Duration) string {
	m := int(math.Round(d.Minutes()/5)) * 5
	return strconv.Itoa(max(m, 5))
}

func intensity(rate float64) string {
	switch {
	case rate < 2.5:
		return "Light"
	case rate < 7.6:
		return "Moderate"
	}
	return "Heavy"
}

// precipitationNoun names what falls at a place: by the forecast symbol of
// the hour, or by the temperature where the symbol shows none.
func precipitationNoun(symbol *string, temperature *float64) string {
	if symbol != nil {
		if code, err := strconv.Atoi(*symbol); err == nil {
			switch c := code % 100; {
			case c >= 51 && c <= 59:
				return "Snow"
			case c == 14 || c == 17 || (c >= 41 && c <= 49):
				return "Sleet"
			case c == 11 || (c >= 21 && c <= 39) || (c >= 61 && c <= 77):
				return "Rain"
			}
		}
	}
	if temperature != nil && *temperature <= 0 {
		return "Snow"
	}
	return "Rain"
}
