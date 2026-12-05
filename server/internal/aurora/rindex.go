package aurora

import (
	"math"
	"time"
)

// Vector is a 10-second average of the geomagnetic field components, nT. A
// missing component is NaN.
type Vector struct {
	X, Y, Z float64
}

// Missing is a Vector with no components.
var Missing = Vector{math.NaN(), math.NaN(), math.NaN()}

func (v Vector) component(i int) float64 {
	switch i {
	case 0:
		return v.X
	case 1:
		return v.Y
	}
	return v.Z
}

// RValue is the R-index of one station at one time.
type RValue struct {
	Station string
	Time    time.Time
	R       float64
}

const (
	sampleStep     = 10 * time.Second
	rWindowSamples = 60
	rMinCoverage   = 0.9

	// RIndexStep is the spacing of R-index values.
	RIndexStep = 5 * time.Minute
	// RIndexWindow is the span of samples RIndex reads before its time.
	RIndexWindow = (rWindowSamples + 1) * sampleStep
)

// RIndex is FMI's R-index at `at`: the summed absolute differences of
// consecutive 10-second samples over the 10 minutes before `at`, the older
// five minutes weighted by half, all three components added and the station's
// quiet-time sum subtracted. It is false when more than a tenth of the
// differences are missing. Samples are keyed by UTC time.
func RIndex(samples map[time.Time]Vector, at time.Time, quiet float64) (float64, bool) {
	end := at.UTC().Add(-sampleStep)
	var sum, weight, full float64
	for c := range 3 {
		prev := math.NaN()
		for i := 0; i <= rWindowSamples; i++ {
			t := end.Add(-time.Duration(rWindowSamples-i) * sampleStep)
			v, ok := samples[t]
			cur := math.NaN()
			if ok {
				cur = v.component(c)
			}
			if i > 0 {
				w := 1.0
				if i <= rWindowSamples/2 {
					w = 0.5
				}
				full += w
				if !math.IsNaN(prev) && !math.IsNaN(cur) {
					sum += w * math.Abs(cur-prev)
					weight += w
				}
			}
			prev = cur
		}
	}
	if weight < rMinCoverage*full {
		return 0, false
	}
	return max(0, sum*full/weight-quiet), true
}
