package airquality

import (
	"math"
	"sync"
	"time"
)

// RunInfo is one SILAM run on offer: when it started and the hours it covers.
type RunInfo struct {
	Origin time.Time
	Start  time.Time
	End    time.Time
}

// ModelRun is part of a SILAM run on a regular lat/lon grid. Each field holds
// len(Times) hours of Rows×Cols cells in µg/m³, row 0 southernmost, NaN where
// the model has no value. The bounds are the corner cells' centers.
type ModelRun struct {
	Origin time.Time
	Times  []time.Time
	Rows   int
	Cols   int
	MinLat float64
	MaxLat float64
	MinLon float64
	MaxLon float64
	Fields map[Pollutant][]float32
}

// IndexGrid is the model's index as IndexValue, hour by hour, on the grid of
// the run it came from. Each hour holds Rows×Cols cells, row 0 southernmost,
// NaN where no pollutant has a value.
type IndexGrid struct {
	Origin    time.Time
	FetchedAt time.Time
	Rows      int
	Cols      int
	MinLat    float64
	MaxLat    float64
	MinLon    float64
	MaxLon    float64
	Hours     map[time.Time][]float32
}

// IndexGrid rates every cell of every hour of the run.
func (r *ModelRun) IndexGrid() *IndexGrid {
	g := &IndexGrid{
		Origin: r.Origin,
		Rows:   r.Rows,
		Cols:   r.Cols,
		MinLat: r.MinLat,
		MaxLat: r.MaxLat,
		MinLon: r.MinLon,
		MaxLon: r.MaxLon,
		Hours:  make(map[time.Time][]float32, len(r.Times)),
	}
	cells := r.Rows * r.Cols
	for t, at := range r.Times {
		values := make([]float32, cells)
		for i := range values {
			var best float64
			for _, b := range bounds {
				field := r.Fields[b.pollutant]
				if len(field) < (t+1)*cells {
					continue
				}
				if v := float64(field[t*cells+i]); !math.IsNaN(v) {
					best = max(best, subIndexValue(b.limits, max(v, 0)))
				}
			}
			values[i] = float32(math.NaN())
			if best > 0 {
				values[i] = float32(best)
			}
		}
		g.Hours[at] = values
	}
	return g
}

// Fill copies the hours from from onwards that other has and g lacks, when
// both grids are the same.
func (g *IndexGrid) Fill(other *IndexGrid, from time.Time) {
	if other == nil || other.Rows != g.Rows || other.Cols != g.Cols ||
		other.MinLat != g.MinLat || other.MaxLat != g.MaxLat || other.MinLon != g.MinLon || other.MaxLon != g.MaxLon {
		return
	}
	for at, values := range other.Hours {
		if _, ok := g.Hours[at]; !ok && !at.Before(from) {
			g.Hours[at] = values
		}
	}
}

// GridFeed holds the latest index grid for readers on other goroutines.
type GridFeed struct {
	mu   sync.RWMutex
	grid *IndexGrid
}

func (f *GridFeed) Set(g *IndexGrid) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.grid = g
}

// Grid returns the latest grid, or nil before the first fetch. It must not
// be modified.
func (f *GridFeed) Grid() *IndexGrid {
	f.mu.RLock()
	defer f.mu.RUnlock()
	return f.grid
}

// Origin is the run time of the latest grid; zero before the first fetch.
func (f *GridFeed) Origin() time.Time {
	if g := f.Grid(); g != nil {
		return g.Origin
	}
	return time.Time{}
}
