package fetcher

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/airquality"
)

type gridRequest struct {
	origin, start, end time.Time
}

type fakeAirQualityGridSource struct {
	runs     []airquality.RunInfo
	fail     map[time.Time]bool
	requests []gridRequest
}

func (f *fakeAirQualityGridSource) FetchAirQualityRuns(context.Context) ([]airquality.RunInfo, error) {
	return f.runs, nil
}

func (f *fakeAirQualityGridSource) FetchAirQualityRun(_ context.Context, run airquality.RunInfo, start, end time.Time) (*airquality.ModelRun, error) {
	f.requests = append(f.requests, gridRequest{run.Origin, start, end})
	if f.fail[run.Origin] {
		return nil, errors.New("download failed")
	}
	m := &airquality.ModelRun{Origin: run.Origin, Rows: 1, Cols: 1, Fields: map[airquality.Pollutant][]float32{}}
	for t := start; !t.After(end); t = t.Add(time.Hour) {
		m.Times = append(m.Times, t)
		m.Fields[airquality.PM25] = append(m.Fields[airquality.PM25], 1)
	}
	return m, nil
}

func silamRun(origin time.Time) airquality.RunInfo {
	return airquality.RunInfo{Origin: origin, Start: origin.Add(time.Hour), End: origin.Add(120 * time.Hour)}
}

func TestAirQualityGridFetcherFillsHoursBeforeTheRun(t *testing.T) {
	today := time.Date(2026, 12, 12, 0, 0, 0, 0, time.UTC)
	now := today.Add(6*time.Hour + 20*time.Minute)
	source := &fakeAirQualityGridSource{runs: []airquality.RunInfo{silamRun(today.Add(-24 * time.Hour)), silamRun(today)}}
	feed := &airquality.GridFeed{}
	f := NewAirQualityGridFetcher(source, feed)
	f.now = func() time.Time { return now }

	f.update(context.Background())

	if len(source.requests) != 2 {
		t.Fatalf("got %d downloads, want the new run and the hours before it", len(source.requests))
	}
	from := today.Add(-6 * time.Hour)
	if got := source.requests[0]; !got.origin.Equal(today) || !got.start.Equal(today.Add(time.Hour)) {
		t.Errorf("first download = %+v, want today's run from its start", got)
	}
	if got := source.requests[1]; !got.start.Equal(from) || !got.end.Equal(today) {
		t.Errorf("second download = %+v, want yesterday's run from %v to %v", got, from, today)
	}
	grid := feed.Grid()
	if grid == nil || !grid.Origin.Equal(today) {
		t.Fatalf("feed holds %+v, want today's run", grid)
	}
	if _, ok := grid.Hours[from]; !ok {
		t.Errorf("grid lacks %v, 12 hours back", from)
	}
	if want := 7 + 120; len(grid.Hours) != want {
		t.Errorf("grid has %d hours, want %d", len(grid.Hours), want)
	}

	f.update(context.Background())
	if len(source.requests) != 2 {
		t.Errorf("an unchanged run was downloaded again")
	}
}

func TestAirQualityGridFetcherReusesTheHeldRun(t *testing.T) {
	yesterday := time.Date(2026, 12, 11, 0, 0, 0, 0, time.UTC)
	today := yesterday.Add(24 * time.Hour)
	source := &fakeAirQualityGridSource{runs: []airquality.RunInfo{silamRun(yesterday)}}
	feed := &airquality.GridFeed{}
	f := NewAirQualityGridFetcher(source, feed)
	f.now = func() time.Time { return yesterday.Add(6 * time.Hour) }
	f.update(context.Background())

	source.runs = append(source.runs, silamRun(today))
	source.requests = nil
	f.now = func() time.Time { return today.Add(6 * time.Hour) }
	f.update(context.Background())

	if len(source.requests) != 1 {
		t.Fatalf("got %d downloads, want only the new run", len(source.requests))
	}
	if _, ok := feed.Grid().Hours[today.Add(-6*time.Hour)]; !ok {
		t.Error("hours before the new run were not taken from the held one")
	}
}

func TestAirQualityGridFetcherKeepsTheHeldRunOnFailure(t *testing.T) {
	yesterday := time.Date(2026, 12, 11, 0, 0, 0, 0, time.UTC)
	today := yesterday.Add(24 * time.Hour)
	source := &fakeAirQualityGridSource{runs: []airquality.RunInfo{silamRun(yesterday)}}
	feed := &airquality.GridFeed{}
	f := NewAirQualityGridFetcher(source, feed)
	f.now = func() time.Time { return yesterday.Add(6 * time.Hour) }
	f.update(context.Background())

	source.runs = append(source.runs, silamRun(today))
	source.fail = map[time.Time]bool{today: true}
	f.update(context.Background())

	if got := feed.Origin(); !got.Equal(yesterday) {
		t.Errorf("feed origin = %v after a failed download, want %v", got, yesterday)
	}
}
