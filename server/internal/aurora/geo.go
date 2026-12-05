package aurora

import (
	"math"
	"time"
)

// Dipole north geomagnetic pole, IGRF-14 at epoch 2025.
const (
	geomagPoleLat = 80.8
	geomagPoleLon = -72.8
)

func rad(deg float64) float64 { return deg * math.Pi / 180 }
func deg(rad float64) float64 { return rad * 180 / math.Pi }

// GeomagneticLatitude is the dipole geomagnetic latitude of lat/lon, degrees.
func GeomagneticLatitude(lat, lon float64) float64 {
	pl, pn := rad(geomagPoleLat), rad(geomagPoleLon)
	la, lo := rad(lat), rad(lon)
	return deg(math.Asin(math.Sin(la)*math.Sin(pl) + math.Cos(la)*math.Cos(pl)*math.Cos(lo-pn)))
}

// kpThresholds are Yr's Kp thresholds by geomagnetic latitude band (lower
// bound of each band, degrees), after the Norwegian Centre for Space Weather.
var kpThresholds = []struct {
	minLat float64
	kp     int
}{
	{75, 1}, {66, 0}, {64.5, 1}, {62.5, 2}, {60.4, 3}, {58.3, 4},
	{56.3, 5}, {54.2, 6}, {52.2, 7}, {50.1, 8}, {48, 9},
}

// KpThreshold is the Kp at which aurora becomes visible at a geomagnetic
// latitude. South of 48° it is 10, beyond the scale.
func KpThreshold(geomagLat float64) int {
	for _, t := range kpThresholds {
		if geomagLat >= t.minLat {
			return t.kp
		}
	}
	return 10
}

// SolarElevation is the sun's elevation above the horizon at lat/lon at t,
// degrees, without refraction.
func SolarElevation(t time.Time, lat, lon float64) float64 {
	d := float64(t.UTC().UnixNano())/float64(24*time.Hour) - 10957.5
	g := rad(357.529 + 0.98560028*d)
	q := 280.459 + 0.98564736*d
	l := rad(q + 1.915*math.Sin(g) + 0.020*math.Sin(2*g))
	e := rad(23.439 - 0.00000036*d)
	ra := math.Atan2(math.Cos(e)*math.Sin(l), math.Cos(l))
	dec := math.Asin(math.Sin(e) * math.Sin(l))
	gmst := math.Mod(18.697374558+24.06570982441908*d, 24)
	ha := rad(gmst*15+lon) - ra
	la := rad(lat)
	return deg(math.Asin(math.Sin(la)*math.Sin(dec) + math.Cos(la)*math.Cos(dec)*math.Cos(ha)))
}
