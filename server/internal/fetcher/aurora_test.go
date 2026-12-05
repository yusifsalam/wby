package fetcher

import (
	"bufio"
	"context"
	"errors"
	"math"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"wby/internal/aurora"
	"wby/internal/fmi"
)

type magStub struct {
	values []fmi.MagnetometerValue
	calls  [][2]time.Time
	failAt int
}

func (m *magStub) FetchMagnetometer(ctx context.Context, start, end time.Time) ([]fmi.MagnetometerValue, error) {
	m.calls = append(m.calls, [2]time.Time{start, end})
	if m.failAt > 0 && len(m.calls) == m.failAt {
		return nil, errors.New("FMI down")
	}
	var out []fmi.MagnetometerValue
	for _, v := range m.values {
		if !v.Time.Before(start) && !v.Time.After(end) {
			out = append(out, v)
		}
	}
	return out, nil
}

// kilpisjarviValues reads the R-index fixture of the aurora package: the
// samples behind FMI's R of 58.5 at Kilpisjärvi at 08:20 UTC.
func kilpisjarviValues(t *testing.T) []fmi.MagnetometerValue {
	t.Helper()
	f, err := os.Open("../aurora/testdata/kil_window.csv")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	var out []fmi.MagnetometerValue
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		if strings.HasPrefix(sc.Text(), "#") {
			continue
		}
		parts := strings.Split(sc.Text(), ",")
		ts, _ := time.Parse(time.RFC3339, parts[0])
		for i, c := range []byte("XYZ") {
			v, _ := strconv.ParseFloat(parts[i+1], 64)
			out = append(out, fmi.MagnetometerValue{Lat: 69.058, Lon: 20.7747, Time: ts, Component: c, Value: v})
		}
	}
	return out
}

func TestComputeRIndex(t *testing.T) {
	mark := time.Date(2026, 12, 5, 8, 20, 0, 0, time.UTC)
	mag := &magStub{values: kilpisjarviValues(t)}
	a := NewAuroraFetcher(mag, nil, nil, nil)

	helsinki, _ := time.LoadLocation("Europe/Helsinki")
	values, err := a.computeRIndex(context.Background(), mark.Add(-5*time.Minute).In(helsinki), mark.Add(90*time.Second).In(helsinki))
	if err != nil {
		t.Fatal(err)
	}
	if len(values) != 1 {
		t.Fatalf("got %d values, want only the 08:20 mark (08:15 lacks its older samples): %+v", len(values), values)
	}
	v := values[0]
	if v.Station != "KIL" || !v.Time.Equal(mark) || math.Abs(v.R-58.5) > 0.01 {
		t.Fatalf("value = %+v, want KIL 58.5 at %v", v, mark)
	}
	if got := mag.calls[0][0]; !got.Equal(mark.Add(-5*time.Minute - aurora.RIndexWindow)) {
		t.Fatalf("fetch started at %v", got)
	}
}

func TestComputeRIndexSkipsMarksAheadOfData(t *testing.T) {
	mark := time.Date(2026, 12, 5, 8, 20, 0, 0, time.UTC)
	values := kilpisjarviValues(t)
	values = values[:len(values)-3]
	a := NewAuroraFetcher(&magStub{values: values}, nil, nil, nil)

	got, err := a.computeRIndex(context.Background(), mark, mark.Add(90*time.Second))
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 0 {
		t.Fatalf("a mark whose last sample has not arrived gave %+v", got)
	}
}

func TestComputeRIndexChunksAndKeepsPartialResults(t *testing.T) {
	now := time.Date(2026, 12, 5, 8, 21, 30, 0, time.UTC)
	mag := &magStub{values: kilpisjarviValues(t), failAt: 4}
	a := NewAuroraFetcher(mag, nil, nil, nil)

	values, err := a.computeRIndex(context.Background(), now.Add(-6*time.Hour).Truncate(aurora.RIndexStep), now)
	if err == nil {
		t.Fatal("expected the failed chunk's error")
	}
	if len(mag.calls) != 4 {
		t.Fatalf("made %d calls, want 3 chunks and the failing fourth", len(mag.calls))
	}
	if len(values) != 0 {
		t.Fatalf("got %+v; the fixture samples lie in the failed chunk", values)
	}
}

func TestRIndexFirstMark(t *testing.T) {
	now := time.Date(2026, 12, 5, 12, 1, 40, 0, time.UTC)
	if got, want := rIndexFirstMark(time.Time{}, now), time.Date(2026, 12, 5, 6, 0, 0, 0, time.UTC); !got.Equal(want) {
		t.Errorf("empty table: first mark %v, want %v", got, want)
	}
	latest := time.Date(2026, 12, 5, 11, 55, 0, 0, time.UTC)
	if got, want := rIndexFirstMark(latest, now), time.Date(2026, 12, 5, 11, 45, 0, 0, time.UTC); !got.Equal(want) {
		t.Errorf("recent: first mark %v, want %v", got, want)
	}
	old := time.Date(2026, 12, 4, 12, 0, 0, 0, time.UTC)
	if got, want := rIndexFirstMark(old, now), time.Date(2026, 12, 5, 6, 0, 0, 0, time.UTC); !got.Equal(want) {
		t.Errorf("after a long gap: first mark %v, want %v", got, want)
	}
}
