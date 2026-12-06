package store

import (
	"context"
	"slices"
	"testing"
	"time"

	"wby/internal/warnings"
)

func square(minLat, minLon, maxLat, maxLon float64) []float64 {
	return []float64{minLat, minLon, minLat, maxLon, maxLat, maxLon, maxLat, minLon, minLat, minLon}
}

func placeIDs(list []warnings.PlaceWarning) []string {
	ids := make([]string, len(list))
	for i, w := range list {
		ids[i] = w.ID
	}
	slices.Sort(ids)
	return ids
}

func TestWarningsRoundTrip(t *testing.T) {
	s := testStore(t)
	ctx := context.Background()
	var live int
	if err := s.pool.QueryRow(ctx, `SELECT COUNT(*) FROM warnings WHERE id NOT LIKE 'T\_%'`).Scan(&live); err != nil {
		t.Fatal(err)
	}
	if live > 0 {
		t.Skip("the warnings table holds live data, which this test would replace")
	}
	t.Cleanup(func() { s.pool.Exec(ctx, `DELETE FROM warnings`) })

	now := time.Now().UTC().Truncate(time.Second)
	prob := 30.0
	texts := map[string]warnings.Text{
		warnings.English: {Event: "Wind warning", Headline: "h", Description: "d", Impacts: "i"},
		warnings.Finnish: {Event: "Tuulivaroitus", Headline: "h", Description: "d"},
	}
	land := warnings.Alert{
		ID: "T_land", Event: "wind", Severity: warnings.Yellow,
		Sent: now, Onset: now.Add(time.Hour), Expires: now.Add(6 * time.Hour),
		Parameters: warnings.Parameters{Probability: &prob, Causes: []string{"snow"}},
		Texts:      texts,
		Areas: []warnings.Area{{
			Names: map[string]string{warnings.English: "Testland"}, GeocodeKind: "ISO 3166-2", Geocode: "FI-99",
			Polygons: [][]float64{square(62, 25, 63, 26)},
		}},
	}
	sea := warnings.Alert{
		ID: "T_sea", Event: "seaWind", Severity: warnings.Orange,
		Sent: now, Onset: now, Expires: now.Add(6 * time.Hour), Texts: texts,
		Areas: []warnings.Area{
			{Names: map[string]string{warnings.English: "Far Sea"}, Polygons: [][]float64{square(60, 18, 61, 19)}},
			{Names: map[string]string{warnings.English: "Near Sea"}, Polygons: [][]float64{square(60, 20, 61, 21), square(59, 20, 59.5, 21)}},
		},
	}
	expired := warnings.Alert{
		ID: "T_old", Event: "rain", Severity: warnings.Red,
		Sent: now.Add(-48 * time.Hour), Onset: now.Add(-24 * time.Hour), Expires: now.Add(-time.Hour), Texts: texts,
		Areas: []warnings.Area{{Names: map[string]string{}, Polygons: [][]float64{square(62, 25, 63, 26)}}},
	}
	bowtie := warnings.Alert{
		ID: "T_bowtie", Event: "rain", Severity: warnings.Yellow,
		Sent: now, Onset: now, Expires: now.Add(time.Hour), Texts: texts,
		Areas: []warnings.Area{{Names: map[string]string{}, Polygons: [][]float64{{66, 24, 67, 25, 66, 25, 67, 24, 66, 24}}}},
	}
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{land, sea, expired, bowtie}); err != nil {
		t.Fatal(err)
	}

	const radius = 10_000
	// One degree of longitude is about 54.8 km at 60.5° N.
	cases := []struct {
		name     string
		lat, lon float64
		want     []string
	}{
		{"inside the land area", 62.5, 25.5, []string{"T_land"}},
		{"5 km outside the land area", 62.5, 26.1, nil},
		{"inside the sea area", 60.5, 20.5, []string{"T_sea"}},
		{"5 km from the sea area", 60.5, 21.0912, []string{"T_sea"}},
		{"15 km from the sea area", 60.5, 21.2737, nil},
		{"inside one half of the bow tie", 66.5, 24.1, []string{"T_bowtie"}},
		{"between the halves of the bow tie", 66.25, 24.5, nil},
	}
	for _, c := range cases {
		got, err := s.WarningsAt(ctx, c.lat, c.lon, radius)
		if err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		if ids := placeIDs(got); !slices.Equal(ids, c.want) {
			t.Errorf("%s: warnings = %v, want %v", c.name, ids, c.want)
		}
	}

	near, err := s.WarningsAt(ctx, 60.5, 21.0912, radius)
	if err != nil || len(near) != 1 {
		t.Fatalf("near the sea area: %v, %v", near, err)
	}
	w := near[0]
	if w.AreaName(warnings.English) != "Near Sea" {
		t.Errorf("matched area = %v, want the nearest one", w.AreaNames)
	}
	if w.RootID != "T_sea" || w.Severity != warnings.Orange || !w.Marine() || !w.Expires.Equal(sea.Expires) ||
		w.Text(warnings.Finnish).Event != "Tuulivaroitus" || w.Text(warnings.English).Impacts != "i" {
		t.Errorf("warning = %+v", w)
	}

	active, err := s.ActiveWarnings(ctx)
	if err != nil {
		t.Fatal(err)
	}
	byID := map[string]warnings.Alert{}
	for _, a := range active {
		byID[a.ID] = a
	}
	if len(active) != 3 || byID["T_old"].ID != "" {
		t.Fatalf("active = %d warnings, want 3 without the expired one", len(active))
	}
	gotSea := byID["T_sea"]
	if len(gotSea.Areas) != 2 || gotSea.Areas[1].Name(warnings.English) != "Near Sea" ||
		len(gotSea.Areas[1].Polygons) != 2 || !slices.Equal(gotSea.Areas[1].Polygons[0], sea.Areas[1].Polygons[0]) {
		t.Errorf("sea areas = %+v", gotSea.Areas)
	}
	gotLand := byID["T_land"]
	if p := gotLand.Parameters; p.Probability == nil || *p.Probability != 30 || !slices.Equal(p.Causes, []string{"snow"}) ||
		gotLand.Areas[0].Geocode != "FI-99" {
		t.Errorf("land = %+v", gotLand)
	}

	update := land
	update.ID, update.References = "T_land2", []string{"T_land"}
	fresh := sea
	fresh.ID = "T_sea_new"
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{update, fresh}); err != nil {
		t.Fatal(err)
	}
	again := land
	again.ID, again.References = "T_land3", []string{"T_land2", "T_land"}
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{again, fresh}); err != nil {
		t.Fatal(err)
	}
	got, err := s.WarningsAt(ctx, 62.5, 25.5, radius)
	if err != nil || len(got) != 1 || got[0].ID != "T_land3" || got[0].RootID != "T_land" {
		t.Fatalf("after two updates: %+v, %v", got, err)
	}
	got, err = s.WarningsAt(ctx, 60.5, 20.5, radius)
	if err != nil || len(got) != 1 || got[0].RootID != "T_sea_new" {
		t.Fatalf("replaced sea warning: %+v, %v", got, err)
	}

	if err := s.ReplaceWarnings(ctx, nil); err != nil {
		t.Fatal(err)
	}
	if active, err := s.ActiveWarnings(ctx); err != nil || len(active) != 0 {
		t.Fatalf("after an empty feed: %v, %v", active, err)
	}
}
