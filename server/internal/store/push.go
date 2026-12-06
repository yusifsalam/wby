package store

import (
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/push"
	"wby/internal/warnings"
	"wby/internal/weather"
)

// ReplacePushDevice stores a device with the places it follows, in place of
// whatever it followed before. Warnings already in force at its places, and
// a daily summary whose minute has passed today, are recorded as sent, so
// registering never sets off a notification of something the app shows.
func (s *Store) ReplacePushDevice(ctx context.Context, d push.Device, now time.Time) error {
	day, minute := push.LocalDay(now)
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		batch := &pgx.Batch{}
		batch.Queue(
			`INSERT INTO push_devices (token, environment, updated_at) VALUES ($1, $2, NOW())
			 ON CONFLICT (token) DO UPDATE SET environment = $2, updated_at = NOW()`,
			d.Token, string(d.Environment),
		)
		batch.Queue(`DELETE FROM push_places WHERE token = $1`, d.Token)
		for seq, p := range d.Places {
			var severity, level *int
			if p.WarningSeverity > 0 {
				v := int(p.WarningSeverity)
				severity = &v
			}
			if p.AuroraLevel > aurora.None {
				v := int(p.AuroraLevel)
				level = &v
			}
			batch.Queue(
				`INSERT INTO push_places (token, place_id, seq, name, lat, lon, geom,
				                          warning_severity, warning_marine, rain_start, rain_stop, aurora_level, summary_minute)
				 VALUES ($1, $2, $3, $4, $5, $6, ST_SetSRID(ST_MakePoint($6, $5), 4326)::geography,
				         $7, $8, $9, $10, $11, $12)`,
				d.Token, p.ID, seq, p.Name, p.Lat, p.Lon,
				severity, p.WarningMarine, p.RainStart, p.RainStop, level, p.SummaryMinute,
			)
		}
		batch.Queue(
			`INSERT INTO push_sent (token, kind, key, level)
			 SELECT p.token, $2::text, w.root_id, MAX(w.severity)
			 FROM push_places p
			 JOIN warnings w ON w.expires_at > NOW()
			 JOIN warning_areas a ON a.warning_id = w.id
			  AND ST_DWithin(a.geom, p.geom, CASE WHEN w.marine THEN $3::float8 ELSE 0 END)
			 WHERE p.token = $1
			 GROUP BY p.token, w.root_id
			 ON CONFLICT (token, kind, key) DO NOTHING`,
			d.Token, push.KindWarning, float64(weather.MarineWarningRadius),
		)
		batch.Queue(
			`INSERT INTO push_sent (token, kind, key)
			 SELECT token, $2::text, place_id || '|' || $3::text
			 FROM push_places
			 WHERE token = $1 AND summary_minute <= $4
			 ON CONFLICT (token, kind, key) DO NOTHING`,
			d.Token, push.KindSummary, day, minute,
		)
		if err := tx.SendBatch(ctx, batch).Close(); err != nil {
			return fmt.Errorf("replace push device: %w", err)
		}
		return nil
	})
}

// DeletePushDevice forgets a device, its places and what was sent to it.
func (s *Store) DeletePushDevice(ctx context.Context, token string) error {
	if _, err := s.pool.Exec(ctx, `DELETE FROM push_devices WHERE token = $1`, token); err != nil {
		return fmt.Errorf("delete push device: %w", err)
	}
	return nil
}

// MarkPushSent records a notification as sent to a device, now.
func (s *Store) MarkPushSent(ctx context.Context, token, kind, key string, level int) error {
	_, err := s.pool.Exec(ctx,
		`INSERT INTO push_sent (token, kind, key, level) VALUES ($1, $2, $3, $4)
		 ON CONFLICT (token, kind, key) DO UPDATE SET level = $4, sent_at = NOW()`,
		token, kind, key, level,
	)
	if err != nil {
		return fmt.Errorf("mark push sent: %w", err)
	}
	return nil
}

// PrunePushSent deletes the records of notifications that can no longer
// matter: of warnings FMI has withdrawn, and of the other kinds after three
// days.
func (s *Store) PrunePushSent(ctx context.Context) (int64, error) {
	tag, err := s.pool.Exec(ctx,
		`DELETE FROM push_sent s
		 WHERE s.sent_at < NOW() - INTERVAL '3 days'
		   AND (s.kind <> $1 OR NOT EXISTS (SELECT 1 FROM warnings w WHERE w.root_id = s.key))`,
		push.KindWarning,
	)
	if err != nil {
		return 0, fmt.Errorf("prune push sent: %w", err)
	}
	return tag.RowsAffected(), nil
}

const pushTargetColumns = `p.token, d.environment, p.place_id, p.name, p.lat, p.lon,
	p.warning_severity, p.warning_marine, p.rain_start, p.rain_stop, p.aurora_level, p.summary_minute`

// pushTargetDest returns where a row of pushTargetColumns scans into, and a
// function that completes the target once it has.
func pushTargetDest(t *push.Target) ([]any, func()) {
	var environment string
	var severity, level *int
	dest := []any{
		&t.Token, &environment, &t.Place.ID, &t.Place.Name, &t.Place.Lat, &t.Place.Lon,
		&severity, &t.Place.WarningMarine, &t.Place.RainStart, &t.Place.RainStop, &level, &t.Place.SummaryMinute,
	}
	return dest, func() {
		t.Environment = apns.Environment(environment)
		if severity != nil {
			t.Place.WarningSeverity = warnings.Severity(*severity)
		}
		if level != nil {
			t.Place.AuroraLevel = aurora.Level(*level)
		}
	}
}

func (s *Store) pushTargets(ctx context.Context, what, query string, args ...any) ([]push.Target, error) {
	rows, err := s.pool.Query(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", what, err)
	}
	defer rows.Close()
	var out []push.Target
	for rows.Next() {
		var t push.Target
		dest, finish := pushTargetDest(&t)
		if err := rows.Scan(dest...); err != nil {
			return nil, fmt.Errorf("scan %s: %w", what, err)
		}
		finish()
		out = append(out, t)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("%s: %w", what, err)
	}
	return out, nil
}

// PendingPushWarnings returns the unexpired warnings each device has not
// been told of at their present severity, one row per place of the device
// they apply to: ordered by device and warning, the most severe issue of a
// warning and the device's first place leading.
func (s *Store) PendingPushWarnings(ctx context.Context) ([]push.WarningTarget, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT `+warningColumns+`, `+pushTargetColumns+`
		 FROM warnings w
		 JOIN warning_areas a ON a.warning_id = w.id
		 JOIN push_places p ON ST_DWithin(a.geom, p.geom, CASE WHEN w.marine THEN $1::float8 ELSE 0 END)
		 JOIN push_devices d ON d.token = p.token
		 LEFT JOIN push_sent s ON s.token = p.token AND s.kind = $2 AND s.key = w.root_id
		 WHERE w.expires_at > NOW()
		   AND w.severity >= p.warning_severity
		   AND (p.warning_marine OR NOT w.marine)
		   AND (s.key IS NULL OR s.level < w.severity)
		 ORDER BY p.token, w.root_id, w.severity DESC, w.onset_at, w.id, p.seq`,
		float64(weather.MarineWarningRadius), push.KindWarning,
	)
	if err != nil {
		return nil, fmt.Errorf("pending push warnings: %w", err)
	}
	defer rows.Close()
	var out []push.WarningTarget
	for rows.Next() {
		var t push.WarningTarget
		dest, finish := pushTargetDest(&t.Target)
		alert, err := scanWarning(rows, dest...)
		if err != nil {
			return nil, err
		}
		finish()
		t.Alert = alert
		out = append(out, t)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("pending push warnings: %w", err)
	}
	return out, nil
}

// PushRainTargets returns the places followed for rain starting or stopping,
// ordered by device.
func (s *Store) PushRainTargets(ctx context.Context) ([]push.RainTarget, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT `+pushTargetColumns+`, started.sent_at, stopped.sent_at
		 FROM push_places p
		 JOIN push_devices d ON d.token = p.token
		 LEFT JOIN push_sent started ON started.token = p.token AND started.kind = $1 AND started.key = p.place_id
		 LEFT JOIN push_sent stopped ON stopped.token = p.token AND stopped.kind = $2 AND stopped.key = p.place_id
		 WHERE p.rain_start OR p.rain_stop
		 ORDER BY p.token, p.seq`,
		push.KindRainStart, push.KindRainStop,
	)
	if err != nil {
		return nil, fmt.Errorf("push rain targets: %w", err)
	}
	defer rows.Close()
	var out []push.RainTarget
	for rows.Next() {
		var t push.RainTarget
		var started, stopped *time.Time
		dest, finish := pushTargetDest(&t.Target)
		if err := rows.Scan(append(dest, &started, &stopped)...); err != nil {
			return nil, fmt.Errorf("scan push rain target: %w", err)
		}
		finish()
		if started != nil {
			t.StartSentAt = *started
		}
		if stopped != nil {
			t.StopSentAt = *stopped
		}
		out = append(out, t)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("push rain targets: %w", err)
	}
	return out, nil
}

// PushAuroraTargets returns the places followed for aurora that have had no
// aurora notification this night, ordered by device.
func (s *Store) PushAuroraTargets(ctx context.Context, night string) ([]push.Target, error) {
	return s.pushTargets(ctx, "push aurora targets",
		`SELECT `+pushTargetColumns+`
		 FROM push_places p
		 JOIN push_devices d ON d.token = p.token
		 LEFT JOIN push_sent s ON s.token = p.token AND s.kind = $1 AND s.key = p.place_id || '|' || $2::text
		 WHERE p.aurora_level IS NOT NULL AND s.key IS NULL
		 ORDER BY p.token, p.seq`,
		push.KindAurora, night,
	)
}

// PushSummaryTargets returns the places whose daily summary came due within
// the last grace minutes of minute and has not been sent on day.
func (s *Store) PushSummaryTargets(ctx context.Context, day string, minute, grace int) ([]push.Target, error) {
	return s.pushTargets(ctx, "push summary targets",
		`SELECT `+pushTargetColumns+`
		 FROM push_places p
		 JOIN push_devices d ON d.token = p.token
		 LEFT JOIN push_sent s ON s.token = p.token AND s.kind = $1 AND s.key = p.place_id || '|' || $2::text
		 WHERE p.summary_minute <= $3 AND p.summary_minute > $3 - $4 AND s.key IS NULL
		 ORDER BY p.token, p.seq`,
		push.KindSummary, day, minute, grace,
	)
}
