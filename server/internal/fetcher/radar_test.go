package fetcher

import (
	"context"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"wby/internal/fmi"
	"wby/internal/weather"
)

type fakeRadarSource struct {
	name      string
	available map[time.Time]bool
	fetches   int
}

func (s *fakeRadarSource) Name() string  { return s.name }
func (s *fakeRadarSource) Encoding() any { return map[string]string{"kind": s.name} }

func (s *fakeRadarSource) FetchFrame(_ context.Context, at time.Time, w io.Writer) error {
	s.fetches++
	if !s.available[at] {
		return fmt.Errorf("%w: %s", fmi.ErrRadarFrameUnavailable, at)
	}
	_, err := io.WriteString(w, s.name+" "+at.Format(time.RFC3339))
	return err
}

// fakeIngester plays gribsvc: it checks the raw download exists and writes the
// requested frame.
type fakeIngester struct {
	dir   string
	mu    sync.Mutex
	calls []weather.RadarIngest
	raw   []string
}

func (g *fakeIngester) IngestRadarFrame(_ context.Context, in weather.RadarIngest) error {
	data, err := os.ReadFile(filepath.Join(g.dir, in.Src))
	if err != nil {
		return err
	}
	g.mu.Lock()
	g.calls = append(g.calls, in)
	g.raw = append(g.raw, string(data))
	g.mu.Unlock()
	return os.WriteFile(filepath.Join(g.dir, in.Out), data, 0o644)
}

type countingNowcast struct{ runs int }

func (n *countingNowcast) RunNowcast(context.Context) error {
	n.runs++
	return nil
}

func TestFetchRadarWindowIngestsPrimaryAndCompareFrames(t *testing.T) {
	dir := t.TempDir()
	latest := time.Now().UTC().Truncate(radarFrameStep)
	prev := latest.Add(-radarFrameStep)

	primary := &fakeRadarSource{name: "wms", available: map[time.Time]bool{prev: true}}
	compare := &fakeRadarSource{name: "s3", available: map[time.Time]bool{latest: true, prev: true}}
	ingest := &fakeIngester{dir: dir}
	nowcast := &countingNowcast{}
	job := RadarJob{
		DataDir: dir,
		BBox:    "19,59,32,71.5",
		Width:   512,
		Height:  1024,
		Span:    radarFrameStep,
		Source:  primary,
		Compare: compare,
		Ingest:  ingest,
		Nowcast: nowcast,
	}
	f := &Fetcher{}
	refreshed := 0

	f.fetchRadarWindow(context.Background(), job, func(context.Context) { refreshed++ }, false)

	if _, err := os.Stat(filepath.Join(dir, weather.RadarFrameFile(prev))); err != nil {
		t.Fatalf("primary frame missing: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, weather.RadarFrameFile(latest))); !os.IsNotExist(err) {
		t.Fatalf("unpublished primary frame should be absent, stat err = %v", err)
	}
	for _, at := range []time.Time{latest, prev} {
		if _, err := os.Stat(filepath.Join(dir, weather.RadarCompareFrameFile(at))); err != nil {
			t.Fatalf("compare frame %s missing: %v", at, err)
		}
	}
	if len(ingest.calls) != 3 {
		t.Fatalf("ingest calls = %d, want 3", len(ingest.calls))
	}
	var primaryCall weather.RadarIngest
	for _, c := range ingest.calls {
		if c.Source == "wms" {
			primaryCall = c
		}
	}
	if primaryCall.Out != weather.RadarFrameFile(prev) || primaryCall.Time != prev.Format(time.RFC3339) ||
		primaryCall.Width != 512 || primaryCall.Height != 1024 || len(primaryCall.BBox) != 4 || primaryCall.BBox[3] != 71.5 {
		t.Fatalf("primary ingest = %+v", primaryCall)
	}
	if enc, ok := primaryCall.Encoding.(map[string]string); !ok || enc["kind"] != "wms" {
		t.Fatalf("primary encoding = %#v", primaryCall.Encoding)
	}
	if !strings.HasPrefix(primaryCall.Src, radarSrcPrefix+"wms_") {
		t.Fatalf("src = %q", primaryCall.Src)
	}

	leftovers, _ := filepath.Glob(filepath.Join(dir, radarSrcPrefix+"*"))
	if len(leftovers) != 0 {
		t.Fatalf("raw downloads left behind: %v", leftovers)
	}
	if nowcast.runs != 1 || refreshed != 1 {
		t.Fatalf("nowcast runs = %d, refreshes = %d, want 1 and 1", nowcast.runs, refreshed)
	}
	if got := f.Status().NewestRadarFrameAt; !got.Equal(prev) {
		t.Fatalf("NewestRadarFrameAt = %v, want %v", got, prev)
	}
}

func TestFetchRadarWindowCompareFramesDoNotTriggerNowcast(t *testing.T) {
	dir := t.TempDir()
	latest := time.Now().UTC().Truncate(radarFrameStep)
	nowcast := &countingNowcast{}
	job := RadarJob{
		DataDir: dir,
		BBox:    "19,59,32,71.5",
		Width:   2,
		Height:  2,
		Span:    0,
		Source:  &fakeRadarSource{name: "wms"},
		Compare: &fakeRadarSource{name: "s3", available: map[time.Time]bool{latest: true}},
		Ingest:  &fakeIngester{dir: dir},
		Nowcast: nowcast,
	}

	(&Fetcher{}).fetchRadarWindow(context.Background(), job, nil, false)

	if nowcast.runs != 0 {
		t.Fatalf("nowcast ran %d times on comparison frames alone", nowcast.runs)
	}
}

func TestFetchRadarWindowSkipsFramesOnDisk(t *testing.T) {
	dir := t.TempDir()
	latest := time.Now().UTC().Truncate(radarFrameStep)
	if err := os.WriteFile(filepath.Join(dir, weather.RadarFrameFile(latest)), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	src := &fakeRadarSource{name: "wms", available: map[time.Time]bool{latest: true}}
	job := RadarJob{DataDir: dir, BBox: "19,59,32,71.5", Width: 2, Height: 2, Span: 0, Source: src, Ingest: &fakeIngester{dir: dir}}

	(&Fetcher{}).fetchRadarWindow(context.Background(), job, nil, false)

	if src.fetches != 0 {
		t.Fatalf("fetched %d times for a frame already on disk", src.fetches)
	}
}

func TestPruneRadarFrames(t *testing.T) {
	dir := t.TempDir()
	f := &Fetcher{}
	job := RadarJob{DataDir: dir, Span: time.Hour}

	old := time.Now().UTC().Add(-3 * time.Hour)
	fresh := time.Now().UTC().Truncate(radarFrameStep)

	oldTif := weather.RadarFrameFile(old)
	oldJSON := oldTif[:len(oldTif)-4] + ".json"
	oldCmp := weather.RadarCompareFrameFile(old)
	freshTif := weather.RadarFrameFile(fresh)
	freshCmp := weather.RadarCompareFrameFile(fresh)
	staleSrc := radarSrcPrefix + "s3_123"
	freshSrc := radarSrcPrefix + "s3_456"
	unrelated := "harmonie_surface.grib2"

	for _, name := range []string{oldTif, oldJSON, oldCmp, freshTif, freshCmp, staleSrc, freshSrc, unrelated} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Chtimes(filepath.Join(dir, staleSrc), old, old); err != nil {
		t.Fatal(err)
	}

	f.pruneRadarFrames(job)

	for _, gone := range []string{oldTif, oldJSON, oldCmp, staleSrc} {
		if _, err := os.Stat(filepath.Join(dir, gone)); !os.IsNotExist(err) {
			t.Fatalf("%s should have been pruned", gone)
		}
	}
	for _, kept := range []string{freshTif, freshCmp, freshSrc, unrelated} {
		if _, err := os.Stat(filepath.Join(dir, kept)); err != nil {
			t.Fatalf("%s should have been kept: %v", kept, err)
		}
	}
}
