package weather

import (
	"context"
	"math"
	"testing"
	"time"
)

func nowcastTestGrid(fill float32) *FieldGrid {
	g := &FieldGrid{Rows: 5, Cols: 5, MinLat: 60, MaxLat: 64, MinLon: 20, MaxLon: 24, Values: make([]float32, 25)}
	for i := range g.Values {
		g.Values[i] = fill
	}
	return g
}

func TestSampleBlockAveragesValidCells(t *testing.T) {
	g := nowcastTestGrid(0)
	// Place at lat 62, lon 22 → centre cell (row 2, col 2).
	g.Values[2*5+2] = 9
	g.Values[1*5+1] = float32(math.NaN())
	got := g.sampleBlock(62, 22, 1)
	if got == nil || *got != 1.13 {
		t.Fatalf("sampleBlock = %v, want 1.13 (9 over 8 valid cells)", got)
	}
}

func TestSampleBlockRowZeroIsNorth(t *testing.T) {
	g := nowcastTestGrid(0)
	g.Values[0] = 4
	if got := g.sampleBlock(64, 20, 0); got == nil || *got != 4 {
		t.Fatalf("north-west corner = %v, want 4", got)
	}
	if got := g.sampleBlock(60, 20, 0); got == nil || *got != 0 {
		t.Fatalf("south-west corner = %v, want 0", got)
	}
}

func TestSampleBlockOutsideCoverage(t *testing.T) {
	g := nowcastTestGrid(float32(math.NaN()))
	if got := g.sampleBlock(62, 22, 1); got != nil {
		t.Fatalf("masked block = %v, want nil", *got)
	}
	if got := nowcastTestGrid(1).sampleBlock(70, 22, 1); got != nil {
		t.Fatalf("off-grid place = %v, want nil", *got)
	}
}

func TestNowcastPointCombinesObservedAndNowcastFrames(t *testing.T) {
	s := newRadarTestService()
	base := time.Now().UTC().Truncate(radarFrameStep)
	origin := base.Add(-radarFrameStep)
	s.SetRadarPrecipitationSource(&fakeRadarSource{})
	s.radarPrecipCache.Set(radarGridKey(origin), &PrecipitationForecastGrid{Grid: nowcastTestGrid(0.5)})
	s.radarPrecipCache.Set(nowcastGridKey(base), &PrecipitationForecastGrid{Grid: nowcastTestGrid(1)})
	s.radarPrecipCache.Set(nowcastGridKey(base.Add(2*radarFrameStep)), &PrecipitationForecastGrid{Grid: nowcastTestGrid(2)})

	out, err := s.GetPrecipitationNowcastPoint(context.Background(), 62, 22)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !out.Origin.Equal(origin) {
		t.Fatalf("Origin = %s, want %s", out.Origin, origin)
	}
	want := []struct {
		at   time.Time
		rate float64
	}{{origin, 0.5}, {base, 1}, {base.Add(2 * radarFrameStep), 2}}
	if len(out.Steps) != len(want) {
		t.Fatalf("got %d steps, want %d", len(out.Steps), len(want))
	}
	for i, w := range want {
		step := out.Steps[i]
		if !step.Time.Equal(w.at) || step.Rate == nil || *step.Rate != w.rate {
			t.Fatalf("step %d = %s %v, want %s %v", i, step.Time, step.Rate, w.at, w.rate)
		}
	}
}

func TestNowcastPointWithoutObservedFrame(t *testing.T) {
	s := newRadarTestService()
	if _, err := s.GetPrecipitationNowcastPoint(context.Background(), 62, 22); err != ErrPrecipitationDisabled {
		t.Fatalf("no source: want ErrPrecipitationDisabled, got %v", err)
	}
	s.SetRadarPrecipitationSource(&fakeRadarSource{})
	if _, err := s.GetPrecipitationNowcastPoint(context.Background(), 62, 22); err != ErrPrecipitationDisabled {
		t.Fatalf("empty cache: want ErrPrecipitationDisabled, got %v", err)
	}
}
