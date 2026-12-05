package aurora

import (
	"math"
	"sync"
	"time"
)

// Ovation is NOAA's OVATION aurora nowcast on a 1° grid, values in percent.
type Ovation struct {
	ObservedAt time.Time
	ForecastAt time.Time
	MinLat     int
	MinLon     int
	Lats       int
	Lons       int
	// Values holds Lats rows of Lons values, south to north, west to east.
	Values []float64
}

// Value is the probability at lat/lon, bilinear between grid points.
func (o Ovation) Value(lat, lon float64) (float64, bool) {
	y, x := lat-float64(o.MinLat), lon-float64(o.MinLon)
	if o.Lats < 2 || o.Lons < 2 || y < 0 || x < 0 || y > float64(o.Lats-1) || x > float64(o.Lons-1) {
		return 0, false
	}
	y0, x0 := min(int(y), o.Lats-2), min(int(x), o.Lons-2)
	fy, fx := y-float64(y0), x-float64(x0)
	at := func(r, c int) float64 { return o.Values[r*o.Lons+c] }
	v := (1-fy)*((1-fx)*at(y0, x0)+fx*at(y0, x0+1)) + fy*((1-fx)*at(y0+1, x0)+fx*at(y0+1, x0+1))
	if math.IsNaN(v) {
		return 0, false
	}
	return v, true
}

// KpPeriod is a three-hour Kp value starting at Start.
type KpPeriod struct {
	Start     time.Time
	Kp        float64
	Predicted bool
}

// KpPeriodLength is the span of one KpPeriod.
const KpPeriodLength = 3 * time.Hour

// KpAt returns the period that contains t.
func KpAt(periods []KpPeriod, t time.Time) (KpPeriod, bool) {
	for _, p := range periods {
		if !t.Before(p.Start) && t.Before(p.Start.Add(KpPeriodLength)) {
			return p, true
		}
	}
	return KpPeriod{}, false
}

// Feed holds the latest NOAA products for readers on other goroutines.
type Feed struct {
	mu      sync.RWMutex
	ovation *Ovation
	kp      []KpPeriod
}

func (f *Feed) SetOvation(o Ovation) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.ovation = &o
}

// Ovation returns the latest OVATION grid, or nil before the first fetch.
func (f *Feed) Ovation() *Ovation {
	f.mu.RLock()
	defer f.mu.RUnlock()
	return f.ovation
}

func (f *Feed) SetKp(periods []KpPeriod) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.kp = periods
}

// Kp returns the latest Kp series, observed and predicted.
func (f *Feed) Kp() []KpPeriod {
	f.mu.RLock()
	defer f.mu.RUnlock()
	return f.kp
}
