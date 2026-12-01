package fetcher

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"wby/internal/fmi"
	"wby/internal/weather"
)

// radarFrameStep is the composite publish cadence.
const radarFrameStep = 5 * time.Minute

// radarSrcPrefix marks raw downloads waiting for gribsvc to ingest them.
const radarSrcPrefix = ".radar_src_"

// RadarSource downloads raw radar frames and describes how gribsvc decodes
// them.
type RadarSource interface {
	Name() string
	FetchFrame(ctx context.Context, at time.Time, w io.Writer) error
	Encoding() any
}

// RadarIngester turns a raw download into a standard frame (gribsvc).
type RadarIngester interface {
	IngestRadarFrame(ctx context.Context, in weather.RadarIngest) error
}

// RadarJob describes the rolling window of radar rain-rate frames to keep on
// disk for gribsvc: where frames come from, the frame grid, and how far back
// to hold.
type RadarJob struct {
	DataDir string
	BBox    string // "minLon,minLat,maxLon,maxLat" (EPSG:4326 degrees)
	Width   int
	Height  int
	Span    time.Duration // how far back frames are kept and backfilled

	Source RadarSource
	// Compare, when non-nil, is a second source fetched into
	// RadarCompareFrameFile frames for side-by-side evaluation. It never
	// feeds the nowcast or the API.
	Compare RadarSource
	Ingest  RadarIngester

	// Nowcast, when non-nil, is run after new frames land (and before
	// onRefresh) so gribsvc re-extrapolates the forecast frames from them.
	Nowcast NowcastRunner
}

// NowcastRunner triggers a gribsvc nowcast recompute.
type NowcastRunner interface {
	RunNowcast(ctx context.Context) error
}

// RunRadarLoop keeps the last Span of radar composite frames on disk: on each
// tick it fetches the newest published frame and backfills any gaps (e.g. after
// a restart), then prunes frames older than the window. Fetch once immediately,
// then on each tick until ctx is cancelled, mirroring RunGribLoop.
func (f *Fetcher) RunRadarLoop(ctx context.Context, job RadarJob, onRefresh func(context.Context)) {
	attrs := []any{"dir", job.DataDir, "span", job.Span, "source", job.Source.Name()}
	if job.Compare != nil {
		attrs = append(attrs, "compare", job.Compare.Name())
	}
	slog.Info("radar fetcher starting", attrs...)

	cycle(ctx, radarFrameStep, func(ctx context.Context) { f.fetchRadarWindow(ctx, job, onRefresh, true) })

	ticker := time.NewTicker(radarFrameStep)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			slog.Info("radar fetcher stopped")
			return
		case <-ticker.C:
			cycle(ctx, radarFrameStep, func(ctx context.Context) { f.fetchRadarWindow(ctx, job, onRefresh, false) })
		}
	}
}

// fetchRadarWindow fills missing frames in the window. onRefresh runs when new
// frames landed, or always when warm is set (startup, when the frames on disk
// are already complete but the caches are empty).
func (f *Fetcher) fetchRadarWindow(ctx context.Context, job RadarJob, onRefresh func(context.Context), warm bool) {
	start := time.Now()
	latest := start.UTC().Truncate(radarFrameStep)
	fetched, compared := 0, 0
	var newest time.Time

	for at := latest; !at.Before(latest.Add(-job.Span)); at = at.Add(-radarFrameStep) {
		if ctx.Err() != nil {
			return
		}
		if ok := f.ensureRadarFrame(ctx, job, job.Source, weather.RadarFrameFile(at), at, &fetched); ok && at.After(newest) {
			newest = at
		}
		if job.Compare != nil {
			f.ensureRadarFrame(ctx, job, job.Compare, weather.RadarCompareFrameFile(at), at, &compared)
		}
	}
	if !newest.IsZero() {
		f.updateStatus(func(s *Status) { s.NewestRadarFrameAt = newest })
	}

	f.pruneRadarFrames(job)

	if compared > 0 {
		slog.Info("radar comparison frames fetched", "frames", compared, "source", job.Compare.Name())
	}
	if fetched > 0 {
		slog.Info("radar frames fetched", "frames", fetched, "source", job.Source.Name(), "duration", time.Since(start))
		if job.Nowcast != nil {
			if err := job.Nowcast.RunNowcast(ctx); err != nil {
				slog.Error("nowcast run failed", "err", err)
			}
		}
	}
	if (fetched > 0 || warm) && onRefresh != nil && ctx.Err() == nil {
		onRefresh(ctx)
	}
}

// ensureRadarFrame reports whether the frame is on disk, downloading and
// ingesting it first when missing (counted in fetched).
func (f *Fetcher) ensureRadarFrame(ctx context.Context, job RadarJob, src RadarSource, name string, at time.Time, fetched *int) bool {
	if _, err := os.Stat(filepath.Join(job.DataDir, name)); err == nil {
		return true
	}
	err := f.downloadRadarFrame(ctx, job, src, name, at)
	if errors.Is(err, fmi.ErrRadarFrameUnavailable) {
		// The newest slot lags publication by a few minutes; older gaps
		// are frames FMI never published. Either way, move on quietly.
		return false
	}
	if err != nil {
		slog.Error("failed to fetch radar frame", "err", err, "source", src.Name(), "frame", at.Format(time.RFC3339))
		return false
	}
	*fetched++
	return true
}

// downloadRadarFrame streams the raw source file into a hidden temp file in
// the data dir and has gribsvc decode it into the frame (gribsvc writes the
// sidecar before renaming the frame into place).
func (f *Fetcher) downloadRadarFrame(ctx context.Context, job RadarJob, src RadarSource, name string, at time.Time) error {
	bbox, err := parseRadarBBox(job.BBox)
	if err != nil {
		return err
	}

	tmp, err := os.CreateTemp(job.DataDir, radarSrcPrefix+src.Name()+"_*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)

	if err := src.FetchFrame(ctx, at, tmp); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}

	return job.Ingest.IngestRadarFrame(ctx, weather.RadarIngest{
		Src:      filepath.Base(tmpName),
		Out:      name,
		Time:     at.UTC().Format(time.RFC3339),
		BBox:     bbox,
		Width:    job.Width,
		Height:   job.Height,
		Encoding: src.Encoding(),
		Source:   src.Name(),
	})
}

func parseRadarBBox(raw string) ([]float64, error) {
	parts := strings.Split(raw, ",")
	if len(parts) != 4 {
		return nil, fmt.Errorf("radar bbox %q: want minLon,minLat,maxLon,maxLat", raw)
	}
	out := make([]float64, 4)
	for i, p := range parts {
		v, err := strconv.ParseFloat(strings.TrimSpace(p), 64)
		if err != nil {
			return nil, fmt.Errorf("radar bbox %q: %w", raw, err)
		}
		out[i] = v
	}
	return out, nil
}

// pruneRadarFrames removes frame tiffs (and their sidecars) older than the
// window, keyed by the timestamp embedded in the filename, plus raw downloads
// a crash left behind.
func (f *Fetcher) pruneRadarFrames(job RadarJob) {
	cutoff := time.Now().UTC().Add(-job.Span - 2*radarFrameStep)

	entries, err := os.ReadDir(job.DataDir)
	if err != nil {
		return
	}
	for _, e := range entries {
		name := e.Name()
		if strings.HasPrefix(name, radarSrcPrefix) {
			if info, err := e.Info(); err == nil && info.ModTime().Before(cutoff) {
				os.Remove(filepath.Join(job.DataDir, name))
			}
			continue
		}
		var stamp string
		switch {
		case strings.HasPrefix(name, "radar_rr_"):
			stamp = strings.TrimPrefix(name, "radar_rr_")
		case strings.HasPrefix(name, "radar_cmp_rr_"):
			stamp = strings.TrimPrefix(name, "radar_cmp_rr_")
		default:
			continue
		}
		stamp = strings.TrimSuffix(strings.TrimSuffix(stamp, ".tif"), ".json")
		at, err := time.Parse("20060102T1504Z", stamp)
		if err != nil || !at.Before(cutoff) {
			continue
		}
		os.Remove(filepath.Join(job.DataDir, name))
	}
}
