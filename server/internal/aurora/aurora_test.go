package aurora

import (
	"bufio"
	"math"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"
)

func loadWindow(t *testing.T) map[time.Time]Vector {
	t.Helper()
	f, err := os.Open("testdata/kil_window.csv")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	samples := map[time.Time]Vector{}
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		if strings.HasPrefix(line, "#") {
			continue
		}
		parts := strings.Split(line, ",")
		ts, err := time.Parse(time.RFC3339, parts[0])
		if err != nil {
			t.Fatal(err)
		}
		var v [3]float64
		for i := range 3 {
			v[i], err = strconv.ParseFloat(parts[i+1], 64)
			if err != nil {
				t.Fatal(err)
			}
		}
		samples[ts] = Vector{v[0], v[1], v[2]}
	}
	return samples
}

var fixtureTime = time.Date(2026, 12, 5, 8, 20, 0, 0, time.UTC)

func TestRIndexMatchesFMI(t *testing.T) {
	kil, _ := StationByCode("KIL")
	r, ok := RIndex(loadWindow(t), fixtureTime, kil.Quiet)
	if !ok {
		t.Fatal("RIndex reported missing data")
	}
	if math.Abs(r-58.5) > 0.01 {
		t.Fatalf("R = %.3f, FMI published 58.5", r)
	}
}

func TestRIndexAcceptsAnyTimeZone(t *testing.T) {
	helsinki, err := time.LoadLocation("Europe/Helsinki")
	if err != nil {
		t.Fatal(err)
	}
	r, ok := RIndex(loadWindow(t), fixtureTime.In(helsinki), 2)
	if !ok || math.Abs(r-58.5) > 0.01 {
		t.Fatalf("R at a Helsinki-zoned time = %v, %v; want 58.5", r, ok)
	}
}

func TestRIndexToleratesFewGaps(t *testing.T) {
	samples := loadWindow(t)
	delete(samples, fixtureTime.Add(-2*time.Minute))
	r, ok := RIndex(samples, fixtureTime, 2)
	if !ok {
		t.Fatal("one missing sample should still give a value")
	}
	if math.Abs(r-58.5) > 6 {
		t.Fatalf("R = %.2f, too far from 58.5", r)
	}
}

func TestRIndexRejectsSparseWindow(t *testing.T) {
	samples := loadWindow(t)
	for i := range 8 {
		delete(samples, fixtureTime.Add(-time.Duration(20+i*30)*time.Second))
	}
	if _, ok := RIndex(samples, fixtureTime, 2); ok {
		t.Fatal("a window missing 16 of 60 differences should be rejected")
	}
	if _, ok := RIndex(samples, fixtureTime.Add(time.Hour), 2); ok {
		t.Fatal("a window with no samples should be rejected")
	}
}

func TestRIndexIsNeverNegative(t *testing.T) {
	samples := map[time.Time]Vector{}
	for i := range 61 {
		samples[fixtureTime.Add(-time.Duration(i+1)*sampleStep)] = Vector{1, 2, 3}
	}
	r, ok := RIndex(samples, fixtureTime, 6)
	if !ok || r != 0 {
		t.Fatalf("R = %v, %v; want 0, true", r, ok)
	}
}

func TestStationAt(t *testing.T) {
	s, ok := StationAt(69.05800, 20.77470)
	if !ok || s.Code != "KIL" {
		t.Fatalf("StationAt(Kilpisjärvi) = %+v, %v", s, ok)
	}
	if _, ok := StationAt(60.5, 24.65); ok {
		t.Fatal("Nurmijärvi is not in open data and should not match")
	}
}

func TestGeomagneticLatitude(t *testing.T) {
	for _, tc := range []struct {
		name     string
		lat, lon float64
		want     float64
		kp       int
	}{
		{"Helsinki", 60.17, 24.94, 57.8, 5},
		{"Oulu", 65.01, 25.47, 62.3, 3},
		{"Utsjoki", 69.91, 27.03, 66.6, 0},
	} {
		got := GeomagneticLatitude(tc.lat, tc.lon)
		if math.Abs(got-tc.want) > 0.2 {
			t.Errorf("%s: geomagnetic latitude %.2f, want %.1f", tc.name, got, tc.want)
		}
		if kp := KpThreshold(got); kp != tc.kp {
			t.Errorf("%s: Kp threshold %d, want %d", tc.name, kp, tc.kp)
		}
	}
}

func TestKpThresholdBands(t *testing.T) {
	for lat, want := range map[float64]int{80: 1, 75: 1, 74.9: 0, 66: 0, 65.9: 1, 64.5: 1, 64.4: 2, 58.3: 4, 48: 9, 47.9: 10} {
		if got := KpThreshold(lat); got != want {
			t.Errorf("KpThreshold(%v) = %d, want %d", lat, got, want)
		}
	}
}

func TestSolarElevation(t *testing.T) {
	for _, tc := range []struct {
		name string
		at   time.Time
		want float64
	}{
		{"winter solstice noon", time.Date(2026, 12, 21, 10, 18, 0, 0, time.UTC), 6.4},
		{"winter solstice midnight", time.Date(2026, 12, 21, 22, 18, 0, 0, time.UTC), -53.3},
		{"summer solstice noon", time.Date(2026, 6, 21, 10, 22, 0, 0, time.UTC), 53.3},
	} {
		got := SolarElevation(tc.at, 60.17, 24.94)
		if math.Abs(got-tc.want) > 0.3 {
			t.Errorf("%s: elevation %.2f, want %.1f", tc.name, got, tc.want)
		}
	}
}

func TestLevels(t *testing.T) {
	if got := RLevel(0.4, 0.1); got != None {
		t.Errorf("RLevel below half the lower threshold = %v", got)
	}
	if got := RLevel(0.5, 0.2); got != Low {
		t.Errorf("RLevel at half the lower threshold = %v", got)
	}
	if got := RLevel(1, 0.4); got != Medium {
		t.Errorf("RLevel at the lower threshold = %v", got)
	}
	if got := RLevel(3, 1); got != High {
		t.Errorf("RLevel at the upper threshold = %v", got)
	}
	if got := RLevel(6, 2); got != VeryHigh {
		t.Errorf("RLevel at twice the upper threshold = %v", got)
	}
	for kp, want := range map[float64]Level{5: None, 5.67: Low, 7: Low, 8: Medium, 10.33: Medium, 11: High, 13: VeryHigh} {
		if got := KpLevel(kp, 5); got != want {
			t.Errorf("KpLevel(%v, 5) = %v, want %v", kp, got, want)
		}
	}
	for pct, want := range map[float64]Level{0: None, 4.9: None, 5: Low, 30: Medium, 60: High, 80: VeryHigh} {
		if got := OvationLevel(pct); got != want {
			t.Errorf("OvationLevel(%v) = %v, want %v", pct, got, want)
		}
	}
}

func TestSkyChance(t *testing.T) {
	cloud := func(v float64) *float64 { return &v }
	for _, tc := range []struct {
		name string
		sky  Sky
		want Level
	}{
		{"daylight", Sky{SunElevation: 5}, None},
		{"civil twilight", Sky{SunElevation: -3}, None},
		{"nautical twilight", Sky{SunElevation: -9}, Medium},
		{"dark, clear", Sky{SunElevation: -20, CloudCover: cloud(10)}, High},
		{"dark, broken cloud", Sky{SunElevation: -20, CloudCover: cloud(70)}, Medium},
		{"dark, overcast", Sky{SunElevation: -20, CloudCover: cloud(95)}, None},
		{"dark, cloud unknown", Sky{SunElevation: -20}, High},
		{"twilight and broken cloud", Sky{SunElevation: -9, CloudCover: cloud(70)}, Low},
	} {
		if got := tc.sky.Chance(High); got != tc.want {
			t.Errorf("%s: Chance(High) = %v, want %v", tc.name, got, tc.want)
		}
	}
	if got := (Sky{SunElevation: -9}).Chance(None); got != None {
		t.Errorf("Chance(None) in twilight = %v", got)
	}
}

func TestOvationValue(t *testing.T) {
	o := Ovation{MinLat: 60, MinLon: 20, Lats: 2, Lons: 2, Values: []float64{0, 10, 20, 30}}
	if v, ok := o.Value(60.5, 20.5); !ok || v != 15 {
		t.Fatalf("Value(center) = %v, %v; want 15", v, ok)
	}
	if v, ok := o.Value(61, 21); !ok || v != 30 {
		t.Fatalf("Value(corner) = %v, %v; want 30", v, ok)
	}
	if _, ok := o.Value(59.9, 20.5); ok {
		t.Fatal("Value outside the grid should be false")
	}
}

func TestKpAt(t *testing.T) {
	start := time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC)
	periods := []KpPeriod{{Start: start, Kp: 3}, {Start: start.Add(3 * time.Hour), Kp: 4.67}}
	if p, ok := KpAt(periods, start.Add(4*time.Hour)); !ok || p.Kp != 4.67 {
		t.Fatalf("KpAt = %+v, %v", p, ok)
	}
	if _, ok := KpAt(periods, start.Add(6*time.Hour)); ok {
		t.Fatal("KpAt past the last period should be false")
	}
}

func TestSkyDarkness(t *testing.T) {
	for _, c := range []struct{ sun, want float64 }{
		{10, 0}, {-6, 0}, {-9, 0.5}, {-12, 1}, {-30, 1},
	} {
		if got := (Sky{SunElevation: c.sun}).Darkness(); got != c.want {
			t.Errorf("sun %v°: darkness %v, want %v", c.sun, got, c.want)
		}
	}
}
