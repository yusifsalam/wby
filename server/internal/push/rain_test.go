package push

import (
	"testing"
	"time"

	"wby/internal/weather"
)

// nowcast builds a point whose first step is the observed frame at start and
// whose rates follow at five-minute steps; a negative rate is no coverage.
func nowcast(start time.Time, rates ...float64) *weather.PrecipitationNowcastPoint {
	p := &weather.PrecipitationNowcastPoint{Origin: start}
	for i, r := range rates {
		step := weather.NowcastStep{Time: start.Add(time.Duration(i) * 5 * time.Minute)}
		if r >= 0 {
			rate := r
			step.Rate = &rate
		}
		p.Steps = append(p.Steps, step)
	}
	return p
}

func TestNowcastChange(t *testing.T) {
	start := time.Date(2026, 12, 6, 10, 0, 0, 0, time.UTC)
	now := start.Add(2 * time.Minute)
	for _, tc := range []struct {
		name  string
		rates []float64
		want  rainChangeKind
		in    time.Duration
		peak  float64
	}{
		{name: "dry throughout", rates: []float64{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
		{name: "rain arriving", rates: []float64{0, 0, 0, 0.4, 1.2, 3, 2, 1, 0, 0, 0, 0, 0}, want: rainStarting, in: 13 * time.Minute, peak: 3},
		{name: "single wet frame", rates: []float64{0, 0, 0.5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
		{name: "rain beyond the lead", rates: []float64{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1}},
		{name: "below the threshold", rates: []float64{0, 0.05, 0.05, 0.09, 0.05, 0, 0, 0, 0, 0, 0, 0, 0}},
		{name: "raining on", rates: []float64{1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}},
		{name: "rain ending", rates: []float64{1, 1, 0.5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, want: rainStopping, in: 13 * time.Minute},
		{name: "a pause in the rain", rates: []float64{1, 1, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1}},
		{name: "ending past a pause", rates: []float64{1, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0}, want: rainStopping, in: 18 * time.Minute},
		{name: "ending too late to confirm", rates: []float64{1, 1, 1, 1, 0, 0, 0, 0}},
		{name: "ending into no coverage", rates: []float64{1, 1, 0, 0, 0, 0, 0, 0, -1, -1, -1, -1, -1}},
		{name: "no coverage", rates: []float64{-1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1}},
		{name: "observed frame only", rates: []float64{0}},
	} {
		got := nowcastChange(nowcast(start, tc.rates...), now)
		if got.Kind != tc.want || got.In != tc.in || got.Peak != tc.peak {
			t.Errorf("%s: got %+v, want kind %v in %v peak %v", tc.name, got, tc.want, tc.in, tc.peak)
		}
	}

	if got := nowcastChange(nowcast(start.Add(10*time.Minute), 0, 1, 1), now); got.Kind != rainNone {
		t.Errorf("frames all in the future: %+v", got)
	}
	late := start.Add(12 * time.Minute)
	if got := nowcastChange(nowcast(start, 0, 0, 0.4, 1.2, 3, 2, 1, 0, 0, 0, 0, 0, 0), late); got.Kind != rainStopping || got.In != 23*time.Minute {
		t.Errorf("rain that began before now should be read from the newest frame: %+v", got)
	}
}

func TestMinutesText(t *testing.T) {
	for d, want := range map[time.Duration]string{
		time.Minute:      "5",
		7 * time.Minute:  "5",
		8 * time.Minute:  "10",
		13 * time.Minute: "15",
		28 * time.Minute: "30",
	} {
		if got := minutesText(d); got != want {
			t.Errorf("minutesText(%v) = %q, want %q", d, got, want)
		}
	}
}

func TestPrecipitationNoun(t *testing.T) {
	str := func(s string) *string { return &s }
	num := func(v float64) *float64 { return &v }
	for _, tc := range []struct {
		symbol      *string
		temperature *float64
		want        string
	}{
		{str("57"), num(3), "Snow"},
		{str("157"), nil, "Snow"},
		{str("47"), num(-5), "Sleet"},
		{str("38"), num(-1), "Rain"},
		{str("77"), nil, "Rain"},
		{str("7"), num(-4), "Snow"},
		{str("7"), num(0), "Snow"},
		{str("7"), num(2), "Rain"},
		{nil, nil, "Rain"},
		{str("x"), num(-2), "Snow"},
	} {
		if got := precipitationNoun(tc.symbol, tc.temperature); got != tc.want {
			t.Errorf("precipitationNoun(%v, %v) = %q, want %q", deref(tc.symbol), tc.temperature, got, tc.want)
		}
	}
}

func deref(s *string) string {
	if s == nil {
		return "<nil>"
	}
	return *s
}
