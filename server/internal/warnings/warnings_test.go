package warnings

import (
	"testing"
	"time"
)

func TestAssignRoots(t *testing.T) {
	alerts := []Alert{
		{ID: "c", References: []string{"x", "b", "a"}},
		{ID: "d"},
		{ID: "e", References: []string{"unknown"}},
		{ID: "b", References: []string{"x"}},
	}
	AssignRoots(alerts, map[string]string{"a": "a", "b": "a"})
	if alerts[0].RootID != "a" || alerts[1].RootID != "d" || alerts[2].RootID != "e" || alerts[3].RootID != "a" {
		t.Errorf("roots = %q %q %q %q", alerts[0].RootID, alerts[1].RootID, alerts[2].RootID, alerts[3].RootID)
	}
}

func TestSortPlace(t *testing.T) {
	at := time.Date(2026, 12, 6, 12, 0, 0, 0, time.UTC)
	list := []PlaceWarning{
		{Alert: Alert{ID: "sea-red", Event: "seaWind", Severity: Red, Onset: at}},
		{Alert: Alert{ID: "land-later", Event: "wind", Severity: Yellow, Onset: at.Add(time.Hour)}},
		{Alert: Alert{ID: "land-orange", Event: "rain", Severity: Orange, Onset: at.Add(2 * time.Hour)}},
		{Alert: Alert{ID: "land-yellow", Event: "trafficWeather", Severity: Yellow, Onset: at}},
	}
	SortPlace(list)
	want := []string{"land-orange", "land-yellow", "land-later", "sea-red"}
	for i, id := range want {
		if list[i].ID != id {
			t.Fatalf("order = %v, want %v", ids(list), want)
		}
	}
}

func ids(list []PlaceWarning) []string {
	out := make([]string, len(list))
	for i, w := range list {
		out[i] = w.ID
	}
	return out
}

func TestTextFallsBack(t *testing.T) {
	a := Alert{Texts: map[string]Text{English: {Event: "Wind warning"}, Finnish: {Event: "Tuulivaroitus"}}}
	if got := a.Text(Swedish).Event; got != "Wind warning" {
		t.Errorf("sv falls back to %q", got)
	}
	if got := a.Text(Finnish).Event; got != "Tuulivaroitus" {
		t.Errorf("fi = %q", got)
	}
	area := Area{Names: map[string]string{Finnish: "Kainuu", Swedish: "Kajanaland"}}
	if area.Name(English) != "Kainuu" || area.Name(Swedish) != "Kajanaland" {
		t.Errorf("area names = %q %q", area.Name(English), area.Name(Swedish))
	}
}

func TestParseSeverity(t *testing.T) {
	if s, ok := ParseSeverity("orange"); !ok || s != Orange || s.String() != "orange" {
		t.Errorf("orange = %v %v", s, ok)
	}
	if _, ok := ParseSeverity("green"); ok {
		t.Error("green is not a warning")
	}
}
