package fetcher

import (
	"context"
	"errors"
	"testing"
	"time"

	"wby/internal/fmi"
	"wby/internal/warnings"
)

type warningSourceStub struct {
	feed  *fmi.CAPFeed
	etag  string
	err   error
	etags []string
}

func (s *warningSourceStub) FetchWarnings(ctx context.Context, etag string) (*fmi.CAPFeed, string, error) {
	s.etags = append(s.etags, etag)
	if s.err != nil {
		return nil, "", s.err
	}
	if etag != "" && etag == s.etag {
		return nil, etag, nil
	}
	return s.feed, s.etag, nil
}

type warningStoreStub struct {
	sets [][]warnings.Alert
	err  error
}

func (s *warningStoreStub) ReplaceWarnings(ctx context.Context, alerts []warnings.Alert) error {
	if s.err != nil {
		return s.err
	}
	s.sets = append(s.sets, alerts)
	return nil
}

func TestWarningsFetcherUpdate(t *testing.T) {
	published := time.Date(2026, 12, 6, 9, 32, 30, 0, time.UTC)
	source := &warningSourceStub{
		feed: &fmi.CAPFeed{Updated: published, Alerts: []warnings.Alert{{ID: "a"}}},
		etag: `"v1"`,
	}
	store := &warningStoreStub{err: errors.New("database down")}
	feed := &warnings.Feed{}
	w := NewWarningsFetcher(source, store, feed)
	checks := 0
	w.OnChecked(func(context.Context) { checks++ })
	ctx := context.Background()

	w.update(ctx)
	if !feed.CheckedAt().IsZero() || w.etag != "" || checks != 0 {
		t.Fatalf("a failed store counted as an update: checked %v, etag %q, hook runs %d", feed.CheckedAt(), w.etag, checks)
	}

	store.err = nil
	w.update(ctx)
	if len(store.sets) != 1 || len(store.sets[0]) != 1 || !feed.Updated().Equal(published) || feed.CheckedAt().IsZero() {
		t.Fatalf("sets = %v, updated %v, checked %v", store.sets, feed.Updated(), feed.CheckedAt())
	}

	checked := feed.CheckedAt()
	time.Sleep(time.Millisecond)
	w.update(ctx)
	if len(store.sets) != 1 {
		t.Errorf("an unchanged feed was stored again")
	}
	if !feed.CheckedAt().After(checked) || !feed.Updated().Equal(published) {
		t.Errorf("unchanged feed: checked %v (was %v), updated %v", feed.CheckedAt(), checked, feed.Updated())
	}
	if got := source.etags; len(got) != 3 || got[0] != "" || got[1] != "" || got[2] != `"v1"` {
		t.Errorf("etags sent = %q", got)
	}
	if checks != 2 {
		t.Errorf("hook ran %d times after a changed and an unchanged feed, want 2", checks)
	}

	source.err = &fmi.StatusError{Service: "FMI warnings", Code: 404}
	checked = feed.CheckedAt()
	w.update(ctx)
	if len(store.sets) != 1 || !feed.CheckedAt().Equal(checked) || checks != 2 {
		t.Errorf("a failed fetch changed the stored warnings or their check time, or ran the hook (%d runs)", checks)
	}

	source.err = nil
	source.etag = `"v2"`
	source.feed = &fmi.CAPFeed{Updated: published.Add(time.Hour)}
	w.update(ctx)
	if len(store.sets) != 2 || len(store.sets[1]) != 0 || !feed.Updated().Equal(published.Add(time.Hour)) {
		t.Errorf("an empty feed should clear the warnings: sets = %v", store.sets)
	}
}
