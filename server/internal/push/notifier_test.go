package push

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/warnings"
	"wby/internal/weather"
)

type sentRecord struct {
	token, kind, key string
	level            int
}

type storeFake struct {
	warnings  []WarningTarget
	rain      []RainTarget
	aurora    []Target
	summaries []Target

	night   string
	day     string
	minute  int
	marked  []sentRecord
	deleted []string
}

func (s *storeFake) PendingPushWarnings(context.Context) ([]WarningTarget, error) {
	return s.warnings, nil
}
func (s *storeFake) PushRainTargets(context.Context) ([]RainTarget, error) { return s.rain, nil }
func (s *storeFake) PushAuroraTargets(_ context.Context, night string) ([]Target, error) {
	s.night = night
	return s.aurora, nil
}
func (s *storeFake) PushSummaryTargets(_ context.Context, day string, minute, grace int) ([]Target, error) {
	s.day, s.minute = day, minute
	return s.summaries, nil
}
func (s *storeFake) MarkPushSent(_ context.Context, token, kind, key string, level int) error {
	s.marked = append(s.marked, sentRecord{token, kind, key, level})
	return nil
}
func (s *storeFake) DeletePushDevice(_ context.Context, token string) error {
	s.deleted = append(s.deleted, token)
	return nil
}
func (s *storeFake) PrunePushSent(context.Context) (int64, error) { return 0, nil }

type delivery struct {
	env   apns.Environment
	token string
	note  apns.Notification
}

type senderFake struct {
	sent []delivery
	errs map[string]error
}

func (s *senderFake) Send(_ context.Context, env apns.Environment, token string, n apns.Notification) error {
	if err := s.errs[token]; err != nil {
		return err
	}
	s.sent = append(s.sent, delivery{env, token, n})
	return nil
}

type weatherFake struct {
	nowcasts   map[cell]*weather.PrecipitationNowcastPoint
	nowcastErr error
	weather    *weather.WeatherResponse
	weatherErr error
	rindex     []aurora.RValue
	chances    map[cell]aurora.Level
	lookups    int
}

func (w *weatherFake) GetPrecipitationNowcastPoint(_ context.Context, lat, lon float64) (*weather.PrecipitationNowcastPoint, error) {
	w.lookups++
	if w.nowcastErr != nil {
		return nil, w.nowcastErr
	}
	return w.nowcasts[cell{lat, lon}], nil
}
func (w *weatherFake) GetWeather(context.Context, float64, float64) (*weather.WeatherResponse, error) {
	return w.weather, w.weatherErr
}
func (w *weatherFake) RecentRIndex(context.Context) ([]aurora.RValue, error) { return w.rindex, nil }
func (w *weatherFake) AuroraChanceNow(_ context.Context, lat, lon float64, _ []aurora.RValue, _ aurora.Level) (aurora.Level, error) {
	w.lookups++
	return w.chances[cell{lat, lon}], nil
}

var testNow = time.Date(2026, 12, 6, 18, 2, 0, 0, time.UTC)

func testNotifier(s *storeFake, send *senderFake, w *weatherFake) *Notifier {
	n := NewNotifier(s, send, w)
	n.now = func() time.Time { return testNow }
	return n
}

func target(token, placeID, name string, lat, lon float64) Target {
	return Target{Token: token, Environment: apns.Production, Place: Place{ID: placeID, Name: name, Lat: lat, Lon: lon}}
}

func windAlert(id, root string, severity warnings.Severity) warnings.Alert {
	return warnings.Alert{
		ID: id, RootID: root, Event: "wind", Severity: severity,
		Expires: testNow.Add(6 * time.Hour),
		Texts: map[string]warnings.Text{warnings.English: {
			Event:       "Wind warning",
			Headline:    map[warnings.Severity]string{warnings.Yellow: "Yellow", warnings.Orange: "Orange"}[severity] + " wind warning: Uusimaa, Mon 17.00 - Tue 0.00",
			Description: "Strong wind is likely.",
		}},
	}
}

func TestWarningsOnePerDeviceAndWarning(t *testing.T) {
	store := &storeFake{warnings: []WarningTarget{
		{Target: target("a", "gps", "Kallio", 60.18, 24.95), Alert: windAlert("w2", "w1", warnings.Orange)},
		{Target: target("a", "fav", "Espoo", 60.2, 24.65), Alert: windAlert("w2", "w1", warnings.Orange)},
		{Target: target("a", "gps", "Kallio", 60.18, 24.95), Alert: windAlert("w3", "w1", warnings.Yellow)},
		{Target: target("a", "gps", "Kallio", 60.18, 24.95), Alert: windAlert("x1", "x1", warnings.Yellow)},
		{Target: target("b", "gps", "Oulu", 65.01, 25.47), Alert: windAlert("w2", "w1", warnings.Orange)},
	}}
	sender := &senderFake{}
	testNotifier(store, sender, &weatherFake{}).Warnings(context.Background())

	if len(sender.sent) != 3 {
		t.Fatalf("sent %d notifications, want 3: %+v", len(sender.sent), sender.sent)
	}
	first := sender.sent[0]
	if first.token != "a" || first.note.Title != "Orange wind warning" ||
		first.note.Subtitle != "Kallio and Espoo" || first.note.Body != "Strong wind is likely." ||
		first.note.Data["place"] != "gps" || first.note.Data["kind"] != KindWarning {
		t.Errorf("first = %+v", first)
	}
	if !first.note.Expires.Equal(testNow.Add(6 * time.Hour)) {
		t.Errorf("expires = %v", first.note.Expires)
	}
	if sender.sent[1].note.Subtitle != "Kallio" || sender.sent[2].token != "b" {
		t.Errorf("others = %+v", sender.sent[1:])
	}
	want := []sentRecord{
		{"a", KindWarning, "w1", int(warnings.Orange)},
		{"a", KindWarning, "x1", int(warnings.Yellow)},
		{"b", KindWarning, "w1", int(warnings.Orange)},
	}
	if fmt.Sprint(store.marked) != fmt.Sprint(want) {
		t.Errorf("marked = %v, want %v", store.marked, want)
	}
}

func TestDeadTokenRemovesDevice(t *testing.T) {
	store := &storeFake{warnings: []WarningTarget{
		{Target: target("dead", "gps", "Kallio", 60.18, 24.95), Alert: windAlert("w1", "w1", warnings.Yellow)},
		{Target: target("dead", "gps", "Kallio", 60.18, 24.95), Alert: windAlert("x1", "x1", warnings.Yellow)},
		{Target: target("live", "gps", "Oulu", 65.01, 25.47), Alert: windAlert("w1", "w1", warnings.Yellow)},
	}}
	sender := &senderFake{errs: map[string]error{"dead": fmt.Errorf("%w: Unregistered", apns.ErrBadToken)}}
	testNotifier(store, sender, &weatherFake{}).Warnings(context.Background())

	if len(store.deleted) != 1 || store.deleted[0] != "dead" {
		t.Errorf("deleted = %v", store.deleted)
	}
	if len(sender.sent) != 1 || sender.sent[0].token != "live" || len(store.marked) != 1 || store.marked[0].token != "live" {
		t.Errorf("sent = %+v, marked = %v", sender.sent, store.marked)
	}
}

func TestPassStopsAfterRepeatedFailures(t *testing.T) {
	store := &storeFake{}
	errs := map[string]error{}
	for i := range 6 {
		token := fmt.Sprintf("t%d", i)
		store.warnings = append(store.warnings, WarningTarget{
			Target: target(token, "gps", "Kallio", 60.18, 24.95), Alert: windAlert("w1", "w1", warnings.Yellow),
		})
		if i < 4 {
			errs[token] = &apns.Error{Status: 503}
		}
	}
	sender := &senderFake{errs: errs}
	testNotifier(store, sender, &weatherFake{}).Warnings(context.Background())
	if len(sender.sent) != 0 || len(store.marked) != 0 || len(store.deleted) != 0 {
		t.Errorf("sent = %d, marked = %d, deleted = %d after an outage", len(sender.sent), len(store.marked), len(store.deleted))
	}
}

func rainTarget(token, placeID string, at cell, start, stop bool) RainTarget {
	t := RainTarget{Target: target(token, placeID, "Kallio", at.lat, at.lon)}
	t.Place.RainStart, t.Place.RainStop = start, stop
	return t
}

func TestRain(t *testing.T) {
	origin := testNow.Add(-2 * time.Minute)
	arriving := cell{60.18, 24.95}
	ending := cell{61.5, 23.76}
	dry := cell{65.01, 25.47}
	snow := "57"
	w := &weatherFake{
		nowcasts: map[cell]*weather.PrecipitationNowcastPoint{
			arriving: nowcast(origin, 0, 0, 0, 0.4, 1.2, 3, 2, 1, 0, 0, 0, 0, 0),
			ending:   nowcast(origin, 1, 1, 0.5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
			dry:      nowcast(origin, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
		},
		weather: &weather.WeatherResponse{Hourly: []weather.HourlyForecast{{Symbol: &snow}}},
	}
	recently := rainTarget("cooling", "gps", arriving, true, true)
	recently.StartSentAt = testNow.Add(-time.Hour)
	earlier := rainTarget("again", "gps", arriving, true, false)
	earlier.StartSentAt = testNow.Add(-3 * time.Hour)
	store := &storeFake{rain: []RainTarget{
		rainTarget("start", "gps", arriving, true, false),
		rainTarget("stop-only", "gps", arriving, false, true),
		recently,
		earlier,
		rainTarget("stop", "home", ending, true, true),
		rainTarget("start-only", "home", ending, true, false),
		rainTarget("dry", "gps", dry, true, true),
	}}
	sender := &senderFake{}
	testNotifier(store, sender, w).Rain(context.Background())

	if len(sender.sent) != 3 {
		t.Fatalf("sent %d notifications, want 3: %+v", len(sender.sent), sender.sent)
	}
	start := sender.sent[0]
	if start.token != "start" || start.note.Title != "Snow starting soon" || start.note.Subtitle != "Kallio" ||
		start.note.Body != "Moderate snow expected in about 15 minutes." || start.note.CollapseID != "rain-gps" ||
		!start.note.Expires.Equal(testNow.Add(rainLead)) || start.note.Data["kind"] != KindRainStart {
		t.Errorf("start = %+v", start)
	}
	if sender.sent[1].token != "again" {
		t.Errorf("second = %+v", sender.sent[1])
	}
	stop := sender.sent[2]
	if stop.token != "stop" || stop.note.Title != "Snow stopping soon" || stop.note.Body != "Expected to stop in about 15 minutes." ||
		stop.note.Data["place"] != "home" {
		t.Errorf("stop = %+v", stop)
	}
	want := []sentRecord{{"start", KindRainStart, "gps", 0}, {"again", KindRainStart, "gps", 0}, {"stop", KindRainStop, "home", 0}}
	if fmt.Sprint(store.marked) != fmt.Sprint(want) {
		t.Errorf("marked = %v, want %v", store.marked, want)
	}
	if w.lookups != 3 {
		t.Errorf("nowcast lookups = %d, want one per place", w.lookups)
	}
}

func TestRainWithoutRadar(t *testing.T) {
	store := &storeFake{rain: []RainTarget{rainTarget("a", "gps", cell{60.18, 24.95}, true, true)}}
	sender := &senderFake{}
	w := &weatherFake{nowcastErr: weather.ErrPrecipitationDisabled}
	testNotifier(store, sender, w).Rain(context.Background())
	if len(sender.sent) != 0 || w.lookups != 1 {
		t.Errorf("sent = %d, lookups = %d", len(sender.sent), w.lookups)
	}
}

func auroraTarget(token, placeID, name string, at cell, level aurora.Level) Target {
	t := target(token, placeID, name, at.lat, at.lon)
	t.Place.AuroraLevel = level
	return t
}

func TestAurora(t *testing.T) {
	north := cell{69.05, 20.79}
	lapland := cell{68.42, 27.41}
	south := cell{60.18, 24.95}
	w := &weatherFake{
		rindex:  []aurora.RValue{{Station: "KIL", R: 120, Time: testNow}},
		chances: map[cell]aurora.Level{north: aurora.VeryHigh, lapland: aurora.High, south: aurora.Low},
	}
	store := &storeFake{aurora: []Target{
		auroraTarget("a", "gps", "Helsinki", south, aurora.Medium),
		auroraTarget("a", "f1", "Inari", lapland, aurora.Medium),
		auroraTarget("a", "f2", "Kilpisjärvi", north, aurora.High),
		auroraTarget("b", "gps", "Helsinki", south, aurora.Medium),
		auroraTarget("c", "gps", "Helsinki", south, aurora.Low),
	}}
	sender := &senderFake{}
	testNotifier(store, sender, w).Aurora(context.Background())

	if store.night != "2026-12-06" {
		t.Errorf("night = %q", store.night)
	}
	if len(sender.sent) != 2 {
		t.Fatalf("sent %d notifications, want 2: %+v", len(sender.sent), sender.sent)
	}
	a := sender.sent[0]
	if a.token != "a" || a.note.Title != "Very high chance of aurora" || a.note.Subtitle != "Inari and Kilpisjärvi" || a.note.Data["place"] != "f1" {
		t.Errorf("a = %+v", a)
	}
	if c := sender.sent[1]; c.token != "c" || c.note.Title != "Low chance of aurora" || c.note.Subtitle != "Helsinki" {
		t.Errorf("c = %+v", c)
	}
	want := []sentRecord{
		{"a", KindAurora, "f1|2026-12-06", int(aurora.High)},
		{"a", KindAurora, "f2|2026-12-06", int(aurora.VeryHigh)},
		{"c", KindAurora, "gps|2026-12-06", int(aurora.Low)},
	}
	if fmt.Sprint(store.marked) != fmt.Sprint(want) {
		t.Errorf("marked = %v, want %v", store.marked, want)
	}
}

func TestAuroraSkipsWithoutTargetsOrValues(t *testing.T) {
	w := &weatherFake{chances: map[cell]aurora.Level{{60.18, 24.95}: aurora.High}}
	store := &storeFake{aurora: []Target{auroraTarget("a", "gps", "Helsinki", cell{60.18, 24.95}, aurora.Low)}}
	sender := &senderFake{}
	testNotifier(store, sender, w).Aurora(context.Background())
	if len(sender.sent) != 0 || w.lookups != 0 {
		t.Errorf("without r-index values: sent = %d, lookups = %d", len(sender.sent), w.lookups)
	}
}

func TestNight(t *testing.T) {
	helsinki := mustLoadLocation(weather.DefaultPlaceTimezone)
	for _, tc := range []struct {
		at   time.Time
		want string
	}{
		{time.Date(2026, 12, 6, 11, 59, 0, 0, helsinki), "2026-12-05"},
		{time.Date(2026, 12, 6, 12, 0, 0, 0, helsinki), "2026-12-06"},
		{time.Date(2026, 12, 7, 2, 30, 0, 0, helsinki), "2026-12-06"},
	} {
		if got := Night(tc.at); got != tc.want {
			t.Errorf("Night(%v) = %q, want %q", tc.at, got, tc.want)
		}
	}
	if day, minute := LocalDay(time.Date(2026, 12, 6, 22, 30, 0, 0, time.UTC)); day != "2026-12-07" || minute != 30 {
		t.Errorf("LocalDay = %q, %d", day, minute)
	}
}

func TestSummaries(t *testing.T) {
	str := func(s string) *string { return &s }
	num := func(v float64) *float64 { return &v }
	w := &weatherFake{weather: &weather.WeatherResponse{Forecast: []weather.DailyForecast{
		{Date: time.Date(2026, 12, 5, 0, 0, 0, 0, time.UTC), Symbol: str("1")},
		{Date: time.Date(2026, 12, 6, 0, 0, 0, 0, time.UTC), Symbol: str("57"), TempHigh: num(-2), TempLow: num(-8)},
	}}}
	store := &storeFake{summaries: []Target{target("a", "f1", "Tampere", 61.5, 23.76)}}
	sender := &senderFake{}
	n := testNotifier(store, sender, w)
	n.Summaries(context.Background())

	if store.day != "2026-12-06" || store.minute != 20*60+2 {
		t.Errorf("asked for %q minute %d", store.day, store.minute)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent %d notifications", len(sender.sent))
	}
	note := sender.sent[0].note
	if note.Title != "Tampere today" || note.Body != "Light snow. High −2°, low −8°." || note.Data["place"] != "f1" {
		t.Errorf("note = %+v", note)
	}
	if len(store.marked) != 1 || store.marked[0] != (sentRecord{"a", KindSummary, "f1|2026-12-06", 0}) {
		t.Errorf("marked = %v", store.marked)
	}

	sender.sent, store.marked = nil, nil
	w.weatherErr = errors.New("fmi down")
	n.Summaries(context.Background())
	if len(sender.sent) != 0 || len(store.marked) != 0 {
		t.Errorf("a failed forecast was sent or recorded: %v %v", sender.sent, store.marked)
	}

	w.weatherErr = nil
	w.weather = &weather.WeatherResponse{Forecast: []weather.DailyForecast{{Date: time.Date(2026, 12, 7, 0, 0, 0, 0, time.UTC), Symbol: str("1")}}}
	n.Summaries(context.Background())
	if len(sender.sent) != 0 {
		t.Errorf("a forecast without today was sent: %v", sender.sent)
	}
}
