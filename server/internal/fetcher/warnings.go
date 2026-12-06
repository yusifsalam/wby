package fetcher

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"wby/internal/fmi"
	"wby/internal/warnings"
)

const WarningsInterval = 5 * time.Minute

type WarningSource interface {
	FetchWarnings(ctx context.Context, etag string) (*fmi.CAPFeed, string, error)
}

type WarningStore interface {
	ReplaceWarnings(ctx context.Context, alerts []warnings.Alert) error
}

type WarningsFetcher struct {
	source    WarningSource
	store     WarningStore
	feed      *warnings.Feed
	etag      string
	onChecked func(context.Context)
}

func NewWarningsFetcher(source WarningSource, store WarningStore, feed *warnings.Feed) *WarningsFetcher {
	return &WarningsFetcher{source: source, store: store, feed: feed}
}

// OnChecked sets a function to run after every check that leaves the stored
// warnings current, whether or not the feed had changed.
func (w *WarningsFetcher) OnChecked(fn func(context.Context)) {
	w.onChecked = fn
}

// RunLoop keeps the stored warnings in step with FMI's feed.
func (w *WarningsFetcher) RunLoop(ctx context.Context) {
	slog.Info("warnings fetcher starting", "interval", WarningsInterval.String())
	runEvery(ctx, WarningsInterval, w.update)
	slog.Info("warnings fetcher stopped")
}

func (w *WarningsFetcher) update(ctx context.Context) {
	var feed *fmi.CAPFeed
	var etag string
	err := fmi.Retry(ctx, func() error {
		var err error
		feed, etag, err = w.source.FetchWarnings(ctx, w.etag)
		return err
	})
	if errors.Is(err, context.Canceled) {
		return
	}
	if err != nil {
		slog.Error("failed to fetch warnings from FMI", "err", err)
		return
	}
	now := time.Now()
	if feed == nil {
		w.feed.SetChecked(now)
		w.checked(ctx)
		return
	}
	if err := w.store.ReplaceWarnings(ctx, feed.Alerts); err != nil {
		slog.Error("failed to store warnings", "err", err)
		return
	}
	w.etag = etag
	w.feed.Set(feed.Updated, now)
	if feed.Skipped > 0 {
		slog.Warn("warnings feed had unreadable entries", "skipped", feed.Skipped)
	}
	slog.Info("warnings updated", "warnings", len(feed.Alerts), "published", feed.Updated)
	w.checked(ctx)
}

func (w *WarningsFetcher) checked(ctx context.Context) {
	if w.onChecked != nil {
		w.onChecked(ctx)
	}
}
