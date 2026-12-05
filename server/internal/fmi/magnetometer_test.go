package fmi

import (
	"os"
	"testing"
	"time"
)

func TestParseMagnetometer(t *testing.T) {
	data, err := os.ReadFile("testdata/magnetometer.xml")
	if err != nil {
		t.Fatal(err)
	}
	values, err := ParseMagnetometer(data)
	if err != nil {
		t.Fatal(err)
	}
	want := []MagnetometerValue{
		{Lat: 65.89567, Lon: 26.40917, Time: time.Date(2026, 12, 5, 13, 56, 0, 0, time.UTC), Component: 'X', Value: -81.7},
		{Lat: 65.89567, Lon: 26.40917, Time: time.Date(2026, 12, 5, 13, 56, 10, 0, time.UTC), Component: 'X', Value: -81.7},
		{Lat: 69.058, Lon: 20.7747, Time: time.Date(2026, 12, 5, 13, 56, 0, 0, time.UTC), Component: 'Z', Value: 2401.3},
	}
	if len(values) != len(want) {
		t.Fatalf("got %d values, want %d (1-minute averages and NaN skipped): %+v", len(values), len(want), values)
	}
	for i := range want {
		if values[i] != want[i] {
			t.Errorf("value %d = %+v, want %+v", i, values[i], want[i])
		}
	}
}
