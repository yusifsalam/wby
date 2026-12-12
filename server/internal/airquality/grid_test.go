package airquality

import (
	"math"
	"testing"
	"time"
)

func TestModelRunIndexGrid(t *testing.T) {
	nan := float32(math.NaN())
	t0 := time.Date(2026, 12, 12, 6, 0, 0, 0, time.UTC)
	run := &ModelRun{
		Times: []time.Time{t0, t0.Add(time.Hour)},
		Rows:  1,
		Cols:  2,
		Fields: map[Pollutant][]float32{
			PM25: {5, nan, 30, nan},
			NO2:  {110, nan, 0, nan},
		},
	}
	g := run.IndexGrid()
	first, second := g.Hours[t0], g.Hours[t0.Add(time.Hour)]
	if math.Abs(float64(first[0])-3.4995) > 1e-4 {
		t.Errorf("first hour cell 0 = %v, want NO2's 3.4995", first[0])
	}
	if !math.IsNaN(float64(first[1])) || !math.IsNaN(float64(second[1])) {
		t.Errorf("cell without values = %v, %v, want NaN", first[1], second[1])
	}
	if math.Abs(float64(second[0])-3.1998) > 1e-4 {
		t.Errorf("second hour cell 0 = %v, want PM2.5's 3.1998", second[0])
	}
}

func TestIndexGridFill(t *testing.T) {
	t0 := time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC)
	g := &IndexGrid{Rows: 1, Cols: 1, MaxLat: 60, Hours: map[time.Time][]float32{t0: {2}}}
	other := &IndexGrid{Rows: 1, Cols: 1, MaxLat: 60, Hours: map[time.Time][]float32{
		t0.Add(-2 * time.Hour): {1},
		t0.Add(-time.Hour):     {1},
		t0:                     {1},
	}}
	g.Fill(other, t0.Add(-time.Hour))
	if len(g.Hours) != 2 || g.Hours[t0][0] != 2 || g.Hours[t0.Add(-time.Hour)] == nil {
		t.Errorf("hours after Fill = %v, want own hour kept and one earlier hour added", g.Hours)
	}

	other.Cols = 2
	g.Fill(other, t0.Add(-3*time.Hour))
	if len(g.Hours) != 2 {
		t.Errorf("Fill from a different grid added hours: %v", g.Hours)
	}
}
