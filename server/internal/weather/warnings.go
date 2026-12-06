package weather

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"wby/internal/warnings"
)

var ErrWarningsDisabled = errors.New("warnings not available")

// marineWarningRadius is how far from a sea area a place still gets that
// area's marine warnings, in meters.
const marineWarningRadius = 10_000

type WarningsStore interface {
	WarningsAt(ctx context.Context, lat, lon, marineRadius float64) ([]warnings.PlaceWarning, error)
	ActiveWarnings(ctx context.Context) ([]warnings.Alert, error)
}

// SetWarnings enables GetWarnings and GetWarningsMap with the stored FMI
// warnings.
func (s *Service) SetWarnings(store WarningsStore, feed *warnings.Feed) {
	s.warningsStore = store
	s.warningsFeed = feed
}

// WarningsResponse is the warnings in force or coming for one place.
// UpdatedAt is when FMI published them; zero when not known.
type WarningsResponse struct {
	UpdatedAt time.Time
	Timezone  string
	Warnings  []warnings.PlaceWarning
}

// WarningsMap is every warning in force or coming, with its areas.
type WarningsMap struct {
	UpdatedAt time.Time
	Timezone  string
	Warnings  []warnings.Alert
}

func (s *Service) GetWarnings(ctx context.Context, lat, lon float64) (*WarningsResponse, error) {
	if !inCoverage(lat, lon) {
		return nil, ErrOutOfCoverage
	}
	if s.warningsStore == nil {
		return nil, ErrWarningsDisabled
	}
	list, err := s.warningsStore.WarningsAt(ctx, lat, lon, marineWarningRadius)
	if err != nil {
		return nil, fmt.Errorf("warnings: %w", err)
	}
	warnings.SortPlace(list)
	return &WarningsResponse{
		UpdatedAt: s.warningsFeed.Updated(),
		Timezone:  DefaultPlaceTimezone,
		Warnings:  list,
	}, nil
}

func (s *Service) GetWarningsMap(ctx context.Context) (*WarningsMap, error) {
	if s.warningsStore == nil {
		return nil, ErrWarningsDisabled
	}
	list, err := s.warningsStore.ActiveWarnings(ctx)
	if err != nil {
		return nil, fmt.Errorf("warnings: %w", err)
	}
	slices.SortFunc(list, warnings.Compare)
	return &WarningsMap{
		UpdatedAt: s.warningsFeed.Updated(),
		Timezone:  DefaultPlaceTimezone,
		Warnings:  list,
	}, nil
}
