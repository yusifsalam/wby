package fmi

import (
	"math"
	"os"
	"testing"
	"time"
)

func TestParseAirQualityRuns(t *testing.T) {
	data, err := os.ReadFile("testdata/silam_grid_runs.xml")
	if err != nil {
		t.Fatal(err)
	}
	runs, err := ParseAirQualityRuns(data)
	if err != nil {
		t.Fatal(err)
	}
	if len(runs) != 3 {
		t.Fatalf("got %d runs, want 3", len(runs))
	}
	last := runs[2]
	if want := time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC); !last.Origin.Equal(want) {
		t.Errorf("newest origin = %v, want %v", last.Origin, want)
	}
	if !last.Start.Equal(last.Origin.Add(time.Hour)) || !last.End.Equal(last.Origin.Add(120*time.Hour)) {
		t.Errorf("newest run covers %v to %v, want origin +1 h to +120 h", last.Start, last.End)
	}
	if !runs[0].Origin.Before(runs[1].Origin) {
		t.Errorf("runs not oldest first: %v, %v", runs[0].Origin, runs[1].Origin)
	}
}

func TestParseSILAMField(t *testing.T) {
	data, err := os.ReadFile("testdata/silam_no2.nc")
	if err != nil {
		t.Fatal(err)
	}
	f, err := ParseSILAMField(data)
	if err != nil {
		t.Fatal(err)
	}
	if f.Rows != 4 || f.Cols != 5 {
		t.Fatalf("grid is %d×%d, want 4×5", f.Rows, f.Cols)
	}
	if f.MinLat != 60.05 || f.MaxLat != 60.35 || f.MinLon != 24.75 || f.MaxLon != 25.15 {
		t.Errorf("bounds = %v..%v N, %v..%v E", f.MinLat, f.MaxLat, f.MinLon, f.MaxLon)
	}
	t0 := time.Date(2026, 12, 12, 6, 0, 0, 0, time.UTC)
	if len(f.Times) != 3 || !f.Times[0].Equal(t0) || !f.Times[2].Equal(t0.Add(2*time.Hour)) {
		t.Errorf("times = %v, want 06, 07, 08 UTC", f.Times)
	}
	if len(f.Values) != 3*4*5 {
		t.Fatalf("got %d values, want 60", len(f.Values))
	}
	for _, c := range []struct {
		hour, row, col int
		want           float64
	}{
		{0, 0, 0, 6.7},
		{0, 3, 4, 3.4},
		{2, 1, 1, 8.1},
	} {
		got := float64(f.Values[c.hour*20+c.row*5+c.col])
		if math.Abs(got-c.want) > 1e-5 {
			t.Errorf("hour %d cell %d,%d = %v, want %v", c.hour, c.row, c.col, got, c.want)
		}
	}
}

func TestReadNetCDFRejectsTruncated(t *testing.T) {
	data, err := os.ReadFile("testdata/silam_no2.nc")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := ParseSILAMField(data[:len(data)-8]); err == nil {
		t.Error("truncated file parsed without error")
	}
	if _, err := ParseSILAMField(data[:200]); err == nil {
		t.Error("truncated header parsed without error")
	}
	if _, err := ParseSILAMField([]byte("<html>")); err == nil {
		t.Error("non-NetCDF body parsed without error")
	}
}
