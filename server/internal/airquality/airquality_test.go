package airquality

import (
	"math"
	"testing"
)

func ptr(v float64) *float64 { return &v }

func TestSubIndex(t *testing.T) {
	tests := []struct {
		pollutant Pollutant
		value     float64
		want      Level
	}{
		{PM25, 0, Good},
		{PM25, 10, Good},
		{PM25, 10.1, Satisfactory},
		{PM25, 25.1, Fair},
		{PM25, 50.1, Poor},
		{PM25, 75.1, VeryPoor},
		{PM10, 20, Good},
		{PM10, 50, Satisfactory},
		{PM10, 100.5, Poor},
		{PM10, 250, VeryPoor},
		{NO2, 40, Good},
		{NO2, 70.1, Fair},
		{NO2, 201, VeryPoor},
		{O3, 60, Good},
		{O3, 72.1, Satisfactory},
		{O3, 141, Poor},
		{SO2, 20, Good},
		{SO2, 81, Fair},
		{SO2, 351, VeryPoor},
		{Pollutant("co"), 5, 0},
	}
	for _, tt := range tests {
		if got := SubIndex(tt.pollutant, tt.value); got != tt.want {
			t.Errorf("SubIndex(%s, %v) = %d, want %d", tt.pollutant, tt.value, got, tt.want)
		}
	}
}

func TestIndex(t *testing.T) {
	tests := []struct {
		name         string
		c            Concentrations
		wantLevel    Level
		wantDominant Pollutant
	}{
		{"nothing measured", Concentrations{}, 0, ""},
		{"all good names the first", Concentrations{PM25: ptr(3), O3: ptr(40)}, Good, PM25},
		{"ozone leads", Concentrations{PM25: ptr(3), PM10: ptr(5.8), NO2: ptr(7.4), O3: ptr(61.1), SO2: ptr(0.5)}, Satisfactory, O3},
		{"street dust", Concentrations{PM25: ptr(12), PM10: ptr(120), NO2: ptr(45)}, Poor, PM10},
		{"tie keeps the first", Concentrations{PM25: ptr(12), O3: ptr(70)}, Satisfactory, PM25},
	}
	for _, tt := range tests {
		level, dominant := tt.c.Index()
		if level != tt.wantLevel || dominant != tt.wantDominant {
			t.Errorf("%s: Index() = %d, %q, want %d, %q", tt.name, level, dominant, tt.wantLevel, tt.wantDominant)
		}
	}
}

func TestDominant(t *testing.T) {
	c := Concentrations{PM25: ptr(3), O3: ptr(61.1)}
	if got := c.Dominant(Satisfactory); got != O3 {
		t.Errorf("Dominant(2) = %q, want o3", got)
	}
	if got := c.Dominant(Fair); got != "" {
		t.Errorf("Dominant(3) = %q, want none", got)
	}
}

func TestLevelString(t *testing.T) {
	want := []string{"", "good", "satisfactory", "fair", "poor", "very_poor", ""}
	for i, w := range want {
		if got := Level(i).String(); got != w {
			t.Errorf("Level(%d) = %q, want %q", i, got, w)
		}
		if Level(i).Valid() != (w != "") {
			t.Errorf("Level(%d).Valid() = %v", i, Level(i).Valid())
		}
	}
}

func TestIndexValue(t *testing.T) {
	tests := []struct {
		name string
		c    Concentrations
		want float64
	}{
		{"nothing", Concentrations{}, 0},
		{"zero", Concentrations{PM25: ptr(0)}, 1},
		{"halfway through good", Concentrations{PM25: ptr(5)}, 1.4995},
		{"at the good bound", Concentrations{PM25: ptr(10)}, 1.999},
		{"halfway through fair", Concentrations{NO2: ptr(110)}, 3.4995},
		{"worst pollutant wins", Concentrations{PM25: ptr(5), O3: ptr(80)}, 2.4995},
		{"very poor", Concentrations{PM10: ptr(250)}, 5.4995},
		{"far beyond very poor", Concentrations{SO2: ptr(5000)}, 5.999},
	}
	for _, tt := range tests {
		got := tt.c.IndexValue()
		if math.Abs(got-tt.want) > 1e-9 {
			t.Errorf("%s: IndexValue() = %v, want %v", tt.name, got, tt.want)
		}
		if level, _ := tt.c.Index(); int(got) != int(level) {
			t.Errorf("%s: IndexValue() = %v, outside level %d", tt.name, got, level)
		}
	}
}
