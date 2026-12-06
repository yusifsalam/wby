package store

import (
	"context"
	"slices"
	"strings"
	"testing"
	"time"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/push"
	"wby/internal/warnings"
)

const pushTestPrefix = "t-push-"

func pushTestStore(t *testing.T) *Store {
	t.Helper()
	s := testStore(t)
	ctx := context.Background()
	var live int
	if err := s.pool.QueryRow(ctx, `SELECT COUNT(*) FROM warnings WHERE id NOT LIKE 'T\_%'`).Scan(&live); err != nil {
		t.Fatal(err)
	}
	if live > 0 {
		t.Skip("the warnings table holds live data, which this test would replace")
	}
	clean := func() {
		s.pool.Exec(ctx, `DELETE FROM warnings`)
		s.pool.Exec(ctx, `DELETE FROM push_devices WHERE token LIKE $1`, pushTestPrefix+"%")
	}
	clean()
	t.Cleanup(clean)
	return s
}

func pushDevice(name string, places ...push.Place) push.Device {
	return push.Device{Token: pushTestPrefix + name, Environment: apns.Sandbox, Places: places}
}

func pendingWarnings(t *testing.T, s *Store) []string {
	t.Helper()
	list, err := s.PendingPushWarnings(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for _, w := range list {
		if name, ok := strings.CutPrefix(w.Token, pushTestPrefix); ok {
			out = append(out, name+" "+w.Place.ID+" "+w.Alert.RootID+" "+w.Alert.Severity.String())
		}
	}
	return out
}

func sentLevel(t *testing.T, s *Store, device, kind, key string) (level int, found bool) {
	t.Helper()
	err := s.pool.QueryRow(context.Background(),
		`SELECT level FROM push_sent WHERE token = $1 AND kind = $2 AND key = $3`, pushTestPrefix+device, kind, key,
	).Scan(&level)
	return level, err == nil
}

func TestPushWarnings(t *testing.T) {
	s := pushTestStore(t)
	ctx := context.Background()
	now := time.Now().UTC().Truncate(time.Second)
	texts := map[string]warnings.Text{warnings.English: {Event: "Wind warning", Headline: "h", Description: "d"}}
	inlandArea := []warnings.Area{{Names: map[string]string{warnings.English: "Testland"}, Polygons: [][]float64{square(62, 25, 63, 26)}}}
	land := warnings.Alert{
		ID: "T_land", Event: "wind", Severity: warnings.Yellow,
		Sent: now, Onset: now, Expires: now.Add(6 * time.Hour), Texts: texts, Areas: inlandArea,
	}
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{land}); err != nil {
		t.Fatal(err)
	}

	inland := push.Place{ID: "inland", Name: "Testland", Lat: 62.5, Lon: 25.5, WarningSeverity: warnings.Yellow}
	second := push.Place{ID: "second", Name: "Testland East", Lat: 62.5, Lon: 25.9, WarningSeverity: warnings.Yellow}
	picky := inland
	picky.WarningSeverity = warnings.Orange
	coast := push.Place{ID: "coast", Name: "Coast", Lat: 60.5, Lon: 21.0912, WarningSeverity: warnings.Yellow}
	sailor := coast
	sailor.WarningMarine = true
	for _, d := range []push.Device{
		pushDevice("a", inland, second), pushDevice("b", picky), pushDevice("c", coast), pushDevice("d", sailor),
	} {
		if err := s.ReplacePushDevice(ctx, d, now); err != nil {
			t.Fatal(err)
		}
	}
	if got := pendingWarnings(t, s); len(got) != 0 {
		t.Fatalf("a warning in force at registration is pending: %v", got)
	}
	for _, device := range []string{"a", "b"} {
		if level, ok := sentLevel(t, s, device, push.KindWarning, "T_land"); !ok || level != int(warnings.Yellow) {
			t.Errorf("device %s: warning in force recorded as %d, %v", device, level, ok)
		}
	}

	raised := land
	raised.ID, raised.References, raised.Severity = "T_land2", []string{"T_land"}, warnings.Orange
	fresh := land
	fresh.ID = "T_fresh"
	sea := warnings.Alert{
		ID: "T_sea", Event: "seaWind", Severity: warnings.Orange,
		Sent: now, Onset: now, Expires: now.Add(6 * time.Hour), Texts: texts,
		Areas: []warnings.Area{{Names: map[string]string{warnings.English: "Near Sea"}, Polygons: [][]float64{square(60, 20, 61, 21)}}},
	}
	expired := land
	expired.ID, expired.Severity, expired.Expires = "T_old", warnings.Red, now.Add(-time.Hour)
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{raised, fresh, sea, expired}); err != nil {
		t.Fatal(err)
	}
	want := []string{
		"a inland T_fresh yellow", "a second T_fresh yellow",
		"a inland T_land orange", "a second T_land orange",
		"b inland T_land orange",
		"d coast T_sea orange",
	}
	if got := pendingWarnings(t, s); !slices.Equal(got, want) {
		t.Fatalf("pending = %q, want %q", got, want)
	}
	list, err := s.PendingPushWarnings(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, w := range list {
		if w.Token == pushTestPrefix+"d" {
			if w.Environment != apns.Sandbox || !w.Place.WarningMarine || w.Place.Name != "Coast" || w.Place.Lat != 60.5 ||
				w.Alert.ID != "T_sea" || w.Alert.Text(warnings.English).Event != "Wind warning" {
				t.Errorf("target = %+v", w)
			}
		}
	}

	if err := s.MarkPushSent(ctx, pushTestPrefix+"a", push.KindWarning, "T_land", int(warnings.Orange)); err != nil {
		t.Fatal(err)
	}
	if got := pendingWarnings(t, s); !slices.Equal(got[:2], want[:2]) || len(got) != 4 {
		t.Fatalf("after marking: pending = %q", got)
	}
	if err := s.ReplacePushDevice(ctx, pushDevice("a", inland), now); err != nil {
		t.Fatal(err)
	}
	if got := pendingWarnings(t, s); len(got) != 2 || got[0] != "b inland T_land orange" {
		t.Fatalf("after registering again: pending = %q", got)
	}
	if level, _ := sentLevel(t, s, "a", push.KindWarning, "T_land"); level != int(warnings.Orange) {
		t.Errorf("registering again reset a sent warning to level %d", level)
	}

	if err := s.DeletePushDevice(ctx, pushTestPrefix+"b"); err != nil {
		t.Fatal(err)
	}
	if got := pendingWarnings(t, s); len(got) != 1 || got[0] != "d coast T_sea orange" {
		t.Fatalf("after deleting a device: pending = %q", got)
	}
	if _, ok := sentLevel(t, s, "b", push.KindWarning, "T_land"); ok {
		t.Error("a deleted device kept its records")
	}
}

func TestPushTargets(t *testing.T) {
	s := pushTestStore(t)
	ctx := context.Background()
	helsinki, err := time.LoadLocation("Europe/Helsinki")
	if err != nil {
		t.Fatal(err)
	}
	morning := time.Date(2026, 12, 6, 7, 0, 0, 0, helsinki)
	eight := 8 * 60

	rainy := push.Place{ID: "home", Name: "Kallio", Lat: 60.18, Lon: 24.95, RainStart: true}
	both := push.Place{ID: "cabin", Name: "Inari", Lat: 68.91, Lon: 27.03, RainStop: true, AuroraLevel: aurora.Medium, SummaryMinute: &eight}
	if err := s.ReplacePushDevice(ctx, pushDevice("e", rainy, both), morning); err != nil {
		t.Fatal(err)
	}
	late := push.Place{ID: "gps", Name: "Oulu", Lat: 65.01, Lon: 25.47, SummaryMinute: &eight}
	if err := s.ReplacePushDevice(ctx, pushDevice("f", late), morning.Add(2*time.Hour)); err != nil {
		t.Fatal(err)
	}
	mine := func(list []push.Target) []string {
		var out []string
		for _, target := range list {
			if name, ok := strings.CutPrefix(target.Token, pushTestPrefix); ok {
				out = append(out, name+" "+target.Place.ID)
			}
		}
		return out
	}

	rain, err := s.PushRainTargets(ctx)
	if err != nil {
		t.Fatal(err)
	}
	var e []push.RainTarget
	for _, r := range rain {
		if r.Token == pushTestPrefix+"e" {
			e = append(e, r)
		}
	}
	if len(e) != 2 || e[0].Place.ID != "home" || !e[0].Place.RainStart || e[0].Place.RainStop || !e[0].StartSentAt.IsZero() ||
		e[1].Place.ID != "cabin" || !e[1].Place.RainStop || e[1].Place.AuroraLevel != aurora.Medium ||
		e[1].Place.SummaryMinute == nil || *e[1].Place.SummaryMinute != eight {
		t.Fatalf("rain targets = %+v", e)
	}
	if err := s.MarkPushSent(ctx, pushTestPrefix+"e", push.KindRainStart, "home", 0); err != nil {
		t.Fatal(err)
	}
	rain, err = s.PushRainTargets(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, r := range rain {
		if r.Token != pushTestPrefix+"e" {
			continue
		}
		if sent := r.Place.ID == "home"; sent != (time.Since(r.StartSentAt) < time.Minute) || !r.StopSentAt.IsZero() {
			t.Errorf("%s: start sent %v, stop sent %v", r.Place.ID, r.StartSentAt, r.StopSentAt)
		}
	}

	night := push.Night(morning.Add(14 * time.Hour))
	targets, err := s.PushAuroraTargets(ctx, night)
	if err != nil {
		t.Fatal(err)
	}
	if got := mine(targets); !slices.Equal(got, []string{"e cabin"}) {
		t.Fatalf("aurora targets = %q", got)
	}
	if err := s.MarkPushSent(ctx, pushTestPrefix+"e", push.KindAurora, push.AuroraKey("cabin", night), int(aurora.High)); err != nil {
		t.Fatal(err)
	}
	if targets, _ = s.PushAuroraTargets(ctx, night); len(mine(targets)) != 0 {
		t.Errorf("an aurora notification repeats in one night: %q", mine(targets))
	}
	if targets, _ = s.PushAuroraTargets(ctx, "2026-12-07"); !slices.Equal(mine(targets), []string{"e cabin"}) {
		t.Errorf("aurora targets the next night = %q", mine(targets))
	}

	day, _ := push.LocalDay(morning)
	for minute, want := range map[int][]string{
		eight - 1:  nil,
		eight:      {"e cabin"},
		eight + 29: {"e cabin"},
		eight + 30: nil,
	} {
		targets, err := s.PushSummaryTargets(ctx, day, minute, 30)
		if err != nil {
			t.Fatal(err)
		}
		if got := mine(targets); !slices.Equal(got, want) {
			t.Errorf("summary targets at minute %d = %q, want %q", minute, got, want)
		}
	}
	if err := s.MarkPushSent(ctx, pushTestPrefix+"e", push.KindSummary, push.SummaryKey("cabin", day), 0); err != nil {
		t.Fatal(err)
	}
	if targets, _ = s.PushSummaryTargets(ctx, day, eight+5, 30); len(mine(targets)) != 0 {
		t.Errorf("a summary repeats in one day: %q", mine(targets))
	}
	if targets, _ = s.PushSummaryTargets(ctx, "2026-12-07", eight+5, 30); !slices.Equal(mine(targets), []string{"e cabin", "f gps"}) {
		t.Errorf("summary targets the next day = %q", mine(targets))
	}
}

func TestPrunePushSent(t *testing.T) {
	s := pushTestStore(t)
	ctx := context.Background()
	now := time.Now().UTC().Truncate(time.Second)
	place := push.Place{ID: "home", Name: "Kallio", Lat: 60.18, Lon: 24.95, RainStart: true}
	if err := s.ReplacePushDevice(ctx, pushDevice("p", place), now); err != nil {
		t.Fatal(err)
	}
	standing := warnings.Alert{
		ID: "T_standing2", Event: "forestFire", Severity: warnings.Yellow,
		Sent: now, Onset: now, Expires: now.Add(time.Hour),
		Texts: map[string]warnings.Text{warnings.English: {Event: "Forest fire warning"}},
		Areas: []warnings.Area{{Names: map[string]string{}, Polygons: [][]float64{square(66, 24, 67, 25)}}},
	}
	if err := s.ReplaceWarnings(ctx, []warnings.Alert{standing}); err != nil {
		t.Fatal(err)
	}
	for _, row := range []struct {
		kind, key string
		age       time.Duration
	}{
		{push.KindRainStart, "home", 4 * 24 * time.Hour},
		{push.KindSummary, "home|recent", time.Hour},
		{push.KindWarning, "T_standing2", 20 * 24 * time.Hour},
		{push.KindWarning, "T_withdrawn", 4 * 24 * time.Hour},
		{push.KindWarning, "T_just_withdrawn", time.Hour},
	} {
		if _, err := s.pool.Exec(ctx,
			`INSERT INTO push_sent (token, kind, key, sent_at) VALUES ($1, $2, $3, $4)`,
			pushTestPrefix+"p", row.kind, row.key, now.Add(-row.age),
		); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := s.PrunePushSent(ctx); err != nil {
		t.Fatal(err)
	}
	rows, err := s.pool.Query(ctx, `SELECT key FROM push_sent WHERE token = $1 ORDER BY key`, pushTestPrefix+"p")
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var keys []string
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			t.Fatal(err)
		}
		keys = append(keys, key)
	}
	slices.Sort(keys)
	if want := []string{"T_just_withdrawn", "T_standing2", "home|recent"}; !slices.Equal(keys, want) {
		t.Errorf("kept = %q, want %q", keys, want)
	}
}
