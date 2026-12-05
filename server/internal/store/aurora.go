package store

import (
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"wby/internal/aurora"
)

func (s *Store) UpsertRIndex(ctx context.Context, values []aurora.RValue) error {
	if len(values) == 0 {
		return nil
	}
	batch := &pgx.Batch{}
	for _, v := range values {
		batch.Queue(
			`INSERT INTO aurora_rindex (station, observed_at, r) VALUES ($1, $2, $3)
			 ON CONFLICT (station, observed_at) DO UPDATE SET r = EXCLUDED.r`,
			v.Station, v.Time, v.R,
		)
	}
	if err := s.pool.SendBatch(ctx, batch).Close(); err != nil {
		return fmt.Errorf("upsert r-index: %w", err)
	}
	return nil
}

// LatestRIndexTime is the newest R-index time of any station; zero when the
// table is empty.
func (s *Store) LatestRIndexTime(ctx context.Context) (time.Time, error) {
	var t *time.Time
	if err := s.pool.QueryRow(ctx, `SELECT MAX(observed_at) FROM aurora_rindex`).Scan(&t); err != nil {
		return time.Time{}, fmt.Errorf("latest r-index time: %w", err)
	}
	if t == nil {
		return time.Time{}, nil
	}
	return *t, nil
}

// RIndexSince returns every station's R-index values from since onwards,
// oldest first.
func (s *Store) RIndexSince(ctx context.Context, since time.Time) ([]aurora.RValue, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT station, observed_at, r FROM aurora_rindex
		 WHERE observed_at >= $1
		 ORDER BY observed_at, station`,
		since,
	)
	if err != nil {
		return nil, fmt.Errorf("r-index since: %w", err)
	}
	defer rows.Close()
	var out []aurora.RValue
	for rows.Next() {
		var v aurora.RValue
		if err := rows.Scan(&v.Station, &v.Time, &v.R); err != nil {
			return nil, fmt.Errorf("scan r-index: %w", err)
		}
		out = append(out, v)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("r-index since: %w", err)
	}
	return out, nil
}

// PruneRIndex deletes R-index values older than a week.
func (s *Store) PruneRIndex(ctx context.Context) (int64, error) {
	tag, err := s.pool.Exec(ctx, `DELETE FROM aurora_rindex WHERE observed_at < NOW() - INTERVAL '7 days'`)
	if err != nil {
		return 0, fmt.Errorf("prune r-index: %w", err)
	}
	return tag.RowsAffected(), nil
}
