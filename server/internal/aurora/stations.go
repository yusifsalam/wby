// Package aurora estimates the chance of seeing the aurora from FMI's
// magnetometer network (the R-index nowcast), NOAA's OVATION nowcast and Kp
// forecast, darkness and cloud cover.
package aurora

import "math"

// Station is a magnetometer station of FMI's R-index service. Lower and Upper
// are FMI's thresholds: R at Lower means a 50% chance of weak aurora, at
// Upper a 50% chance of strong aurora. Quiet is the quiet-time sum FMI
// subtracts to remove instrument noise.
type Station struct {
	Code  string
	Name  string
	Lat   float64
	Lon   float64
	Lower float64
	Upper float64
	Quiet float64
}

// Stations are the R-index stations whose data FMI publishes in open data.
// Thresholds are FMI's; the quiet-time constants were fitted against FMI's
// published R values (December 2026).
var Stations = []Station{
	{Code: "KEV", Name: "Kevo", Lat: 69.756, Lon: 27.007, Lower: 55, Upper: 165, Quiet: 2},
	{Code: "MAS", Name: "Masi", Lat: 69.460, Lon: 23.700, Lower: 58, Upper: 185, Quiet: 2},
	{Code: "KIL", Name: "Kilpisjärvi", Lat: 69.058, Lon: 20.775, Lower: 61, Upper: 210, Quiet: 2},
	{Code: "IVA", Name: "Ivalo", Lat: 68.559, Lon: 27.289, Lower: 72, Upper: 275, Quiet: 2},
	{Code: "PEL", Name: "Pello", Lat: 66.904, Lon: 24.080, Lower: 73, Upper: 285, Quiet: 4},
	{Code: "RAN", Name: "Ranua", Lat: 65.896, Lon: 26.409, Lower: 70, Upper: 240, Quiet: 0},
	{Code: "OUJ", Name: "Oulujärvi", Lat: 64.511, Lon: 27.227, Lower: 68, Upper: 200, Quiet: 2},
	{Code: "MEK", Name: "Mekrijärvi", Lat: 62.774, Lon: 30.968, Lower: 64, Upper: 150, Quiet: 6},
	{Code: "HAN", Name: "Hankasalmi", Lat: 62.254, Lon: 26.597, Lower: 63, Upper: 140, Quiet: 0},
	{Code: "TAR", Name: "Tartu", Lat: 58.264, Lon: 26.460, Lower: 55, Upper: 100, Quiet: 3},
}

// StationAt returns the station at lat/lon, as FMI reports its position.
func StationAt(lat, lon float64) (Station, bool) {
	for _, s := range Stations {
		if math.Abs(s.Lat-lat) < 0.05 && math.Abs(s.Lon-lon) < 0.05 {
			return s, true
		}
	}
	return Station{}, false
}

// StationByCode returns the station with the given code.
func StationByCode(code string) (Station, bool) {
	for _, s := range Stations {
		if s.Code == code {
			return s, true
		}
	}
	return Station{}, false
}
