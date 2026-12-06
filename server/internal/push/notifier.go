package push

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/weather"
)

const (
	// summaryGraceMinutes is how long after its minute a daily summary is
	// still sent, for a server that was down or a forecast that failed.
	summaryGraceMinutes = 30
	summaryInterval     = time.Minute
	pruneInterval       = time.Hour
	// maxPassFailures is how many refusals other than a dead token end a
	// pass, so an outage at Apple is not met with every device in turn.
	maxPassFailures = 3

	warningLifetime = 24 * time.Hour
	auroraLifetime  = time.Hour
	summaryLifetime = 6 * time.Hour
)

type Store interface {
	PendingPushWarnings(ctx context.Context) ([]WarningTarget, error)
	PushRainTargets(ctx context.Context) ([]RainTarget, error)
	PushAuroraTargets(ctx context.Context, night string) ([]Target, error)
	PushSummaryTargets(ctx context.Context, day string, minute, grace int) ([]Target, error)
	MarkPushSent(ctx context.Context, token, kind, key string, level int) error
	DeletePushDevice(ctx context.Context, token string) error
	PrunePushSent(ctx context.Context) (int64, error)
}

type Sender interface {
	Send(ctx context.Context, env apns.Environment, deviceToken string, n apns.Notification) error
}

type Weather interface {
	GetPrecipitationNowcastPoint(ctx context.Context, lat, lon float64) (*weather.PrecipitationNowcastPoint, error)
	GetWeather(ctx context.Context, lat, lon float64) (*weather.WeatherResponse, error)
	RecentRIndex(ctx context.Context) ([]aurora.RValue, error)
	AuroraChanceNow(ctx context.Context, lat, lon float64, values []aurora.RValue, atLeast aurora.Level) (aurora.Level, error)
}

// Notifier sends each registered device the notifications its places are
// due. Every pass reads what is due from the store and records what it sent
// there, so a pass may run at any time and any number of times.
type Notifier struct {
	store   Store
	sender  Sender
	weather Weather
	now     func() time.Time
}

func NewNotifier(store Store, sender Sender, w Weather) *Notifier {
	return &Notifier{store: store, sender: sender, weather: w, now: time.Now}
}

// Run sends the daily summaries as their minute comes and clears out old
// records, until ctx is done.
func (n *Notifier) Run(ctx context.Context) {
	slog.Info("push notifier starting")
	ticker := time.NewTicker(summaryInterval)
	defer ticker.Stop()
	var pruned time.Time
	for {
		passCtx, cancel := context.WithTimeout(ctx, summaryInterval)
		n.Summaries(passCtx)
		if time.Since(pruned) >= pruneInterval {
			pruned = time.Now()
			if deleted, err := n.store.PrunePushSent(passCtx); err != nil {
				if !errors.Is(err, context.Canceled) {
					slog.Error("failed to prune push records", "err", err)
				}
			} else if deleted > 0 {
				slog.Info("pruned push records", "rows", deleted)
			}
		}
		cancel()
		select {
		case <-ctx.Done():
			slog.Info("push notifier stopped")
			return
		case <-ticker.C:
		}
	}
}

// pass is one run over the devices due a kind of notification.
type pass struct {
	n       *Notifier
	kind    string
	gone    map[string]bool
	sent    int
	failed  int
	removed int
}

func (n *Notifier) newPass(kind string) *pass {
	return &pass{n: n, kind: kind, gone: map[string]bool{}}
}

// deliver sends note to the target's device and reports whether Apple took
// it. A device Apple no longer knows is removed.
func (p *pass) deliver(ctx context.Context, t Target, note apns.Notification) bool {
	if p.gone[t.Token] || p.failed >= maxPassFailures || ctx.Err() != nil {
		return false
	}
	err := p.n.sender.Send(ctx, t.Environment, t.Token, note)
	switch {
	case err == nil:
		p.sent++
		return true
	case errors.Is(err, apns.ErrBadToken):
		p.gone[t.Token] = true
		p.removed++
		if err := p.n.store.DeletePushDevice(ctx, t.Token); err != nil {
			slog.Error("failed to remove push device", "err", err)
		}
	default:
		p.failed++
		slog.Warn("push notification not sent", "kind", p.kind, "err", err)
	}
	return false
}

func (p *pass) mark(ctx context.Context, token, kind, key string, level int) {
	if err := p.n.store.MarkPushSent(ctx, token, kind, key, level); err != nil {
		slog.Error("failed to record push notification", "kind", kind, "err", err)
	}
}

func (p *pass) done() {
	if p.sent+p.failed+p.removed > 0 {
		slog.Info("push notifications", "kind", p.kind, "sent", p.sent, "failed", p.failed, "devices_removed", p.removed)
	}
}

func failed(what string, err error) {
	if !errors.Is(err, context.Canceled) {
		slog.Error("push: "+what, "err", err)
	}
}

func placeData(placeID, kind string) map[string]string {
	return map[string]string{"place": placeID, "kind": kind}
}

// Warnings notifies each device of the warnings that are new to it or have
// grown more severe, once per warning however many of its places it covers.
func (n *Notifier) Warnings(ctx context.Context) {
	targets, err := n.store.PendingPushWarnings(ctx)
	if err != nil {
		failed("pending warnings", err)
		return
	}
	now := n.now()
	p := n.newPass(KindWarning)
	for len(targets) > 0 {
		first := targets[0]
		names := []string{first.Place.Name}
		end := 1
		for end < len(targets) && targets[end].Token == first.Token && targets[end].Alert.RootID == first.Alert.RootID {
			if name := targets[end].Place.Name; !slices.Contains(names, name) {
				names = append(names, name)
			}
			end++
		}
		targets = targets[end:]

		expires := now.Add(warningLifetime)
		if first.Alert.Expires.Before(expires) {
			expires = first.Alert.Expires
		}
		note := apns.Notification{
			Title:    warningTitle(first.Alert),
			Subtitle: placeList(names),
			Body:     warningBody(first.Alert),
			Thread:   KindWarning,
			Expires:  expires,
			Data:     placeData(first.Place.ID, KindWarning),
		}
		if p.deliver(ctx, first.Target, note) {
			p.mark(ctx, first.Token, KindWarning, first.Alert.RootID, int(first.Alert.Severity))
		}
	}
	p.done()
}

type cell struct{ lat, lon float64 }

// Rain notifies of rain about to start or stop at the places followed for
// it, from the radar nowcast.
func (n *Notifier) Rain(ctx context.Context) {
	targets, err := n.store.PushRainTargets(ctx)
	if err != nil {
		failed("rain targets", err)
		return
	}
	now := n.now()
	p := n.newPass("rain")
	changes := map[cell]rainChange{}
	nouns := map[cell]string{}
	for _, t := range targets {
		at := cell{t.Place.Lat, t.Place.Lon}
		change, ok := changes[at]
		if !ok {
			point, err := n.weather.GetPrecipitationNowcastPoint(ctx, at.lat, at.lon)
			if errors.Is(err, weather.ErrPrecipitationDisabled) {
				return
			}
			if err != nil {
				failed("nowcast", err)
			} else {
				change = nowcastChange(point, now)
			}
			changes[at] = change
		}

		var kind string
		var last time.Time
		switch {
		case change.Kind == rainStarting && t.Place.RainStart:
			kind, last = KindRainStart, t.StartSentAt
		case change.Kind == rainStopping && t.Place.RainStop:
			kind, last = KindRainStop, t.StopSentAt
		default:
			continue
		}
		if now.Sub(last) < rainCooldown {
			continue
		}
		noun, ok := nouns[at]
		if !ok {
			noun = n.precipitationNoun(ctx, at)
			nouns[at] = noun
		}
		note := apns.Notification{
			Subtitle:   t.Place.Name,
			Thread:     "rain",
			CollapseID: "rain-" + t.Place.ID,
			Expires:    now.Add(rainLead),
			Data:       placeData(t.Place.ID, kind),
		}
		minutes := minutesText(change.In)
		if kind == KindRainStart {
			note.Title = noun + " starting soon"
			note.Body = fmt.Sprintf("%s %s expected in about %s minutes.", intensity(change.Peak), strings.ToLower(noun), minutes)
		} else {
			note.Title = noun + " stopping soon"
			note.Body = fmt.Sprintf("Expected to stop in about %s minutes.", minutes)
		}
		if p.deliver(ctx, t.Target, note) {
			p.mark(ctx, t.Token, kind, t.Place.ID, 0)
		}
	}
	p.done()
}

func (n *Notifier) precipitationNoun(ctx context.Context, at cell) string {
	resp, err := n.weather.GetWeather(ctx, at.lat, at.lon)
	if err != nil {
		failed("weather for the kind of precipitation", err)
		return "Precipitation"
	}
	temperature := resp.Current.Observation.Temperature
	var symbol *string
	if len(resp.Hourly) > 0 {
		symbol = resp.Hourly[0].Symbol
		if temperature == nil {
			temperature = resp.Hourly[0].Temperature
		}
	}
	return precipitationNoun(symbol, temperature)
}

// Aurora notifies each device once a night per place of an aurora chance
// that has reached the level the place asks for.
func (n *Notifier) Aurora(ctx context.Context) {
	now := n.now()
	night := Night(now)
	targets, err := n.store.PushAuroraTargets(ctx, night)
	if err != nil {
		failed("aurora targets", err)
		return
	}
	if len(targets) == 0 {
		return
	}
	values, err := n.weather.RecentRIndex(ctx)
	if err != nil {
		if !errors.Is(err, weather.ErrAuroraDisabled) {
			failed("r-index", err)
		}
		return
	}
	if len(values) == 0 {
		return
	}

	type asked struct {
		cell
		level aurora.Level
	}
	chances := map[asked]aurora.Level{}
	p := n.newPass(KindAurora)
	for len(targets) > 0 {
		end := 1
		for end < len(targets) && targets[end].Token == targets[0].Token {
			end++
		}
		device := targets[:end]
		targets = targets[end:]

		var due []Target
		var levels []aurora.Level
		for _, t := range device {
			key := asked{cell{t.Place.Lat, t.Place.Lon}, t.Place.AuroraLevel}
			chance, ok := chances[key]
			if !ok {
				chance, err = n.weather.AuroraChanceNow(ctx, key.lat, key.lon, values, key.level)
				if err != nil {
					failed("aurora chance", err)
					chance = aurora.None
				}
				chances[key] = chance
			}
			if chance > aurora.None && chance >= t.Place.AuroraLevel {
				due = append(due, t)
				levels = append(levels, chance)
			}
		}
		if len(due) == 0 {
			continue
		}
		names := make([]string, len(due))
		for i, t := range due {
			names[i] = t.Place.Name
		}
		note := apns.Notification{
			Title:    auroraTitle(slices.Max(levels)),
			Subtitle: placeList(names),
			Body:     "Active right now, and the sky is dark and clear enough to see it.",
			Thread:   KindAurora,
			Expires:  now.Add(auroraLifetime),
			Data:     placeData(due[0].Place.ID, KindAurora),
		}
		if p.deliver(ctx, due[0], note) {
			for i, t := range due {
				p.mark(ctx, t.Token, KindAurora, AuroraKey(t.Place.ID, night), int(levels[i]))
			}
		}
	}
	p.done()
}

// Summaries sends today's forecast to the places whose minute has come.
func (n *Notifier) Summaries(ctx context.Context) {
	now := n.now()
	day, minute := LocalDay(now)
	targets, err := n.store.PushSummaryTargets(ctx, day, minute, summaryGraceMinutes)
	if err != nil {
		failed("summary targets", err)
		return
	}
	p := n.newPass(KindSummary)
	for _, t := range targets {
		resp, err := n.weather.GetWeather(ctx, t.Place.Lat, t.Place.Lon)
		if err != nil {
			failed("weather for the daily summary", err)
			continue
		}
		var body string
		for _, f := range resp.Forecast {
			if f.Date.Format(time.DateOnly) == day {
				body = summaryBody(f)
				break
			}
		}
		if body == "" {
			continue
		}
		note := apns.Notification{
			Title:   t.Place.Name + " today",
			Body:    body,
			Thread:  KindSummary,
			Expires: now.Add(summaryLifetime),
			Data:    placeData(t.Place.ID, KindSummary),
		}
		if p.deliver(ctx, t, note) {
			p.mark(ctx, t.Token, KindSummary, SummaryKey(t.Place.ID, day), 0)
		}
	}
	p.done()
}
