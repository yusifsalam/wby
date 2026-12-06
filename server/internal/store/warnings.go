package store

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"wby/internal/warnings"
)

// ReplaceWarnings swaps the stored warnings for alerts, the full set FMI has
// in force. Each alert gets the root of the stored warning it continues.
func (s *Store) ReplaceWarnings(ctx context.Context, alerts []warnings.Alert) error {
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		known, err := warningRoots(ctx, tx)
		if err != nil {
			return err
		}
		warnings.AssignRoots(alerts, known)

		if _, err := tx.Exec(ctx, `DELETE FROM warnings`); err != nil {
			return fmt.Errorf("delete warnings: %w", err)
		}
		if len(alerts) == 0 {
			return nil
		}
		batch := &pgx.Batch{}
		for _, a := range alerts {
			params, err := json.Marshal(a.Parameters)
			if err != nil {
				return fmt.Errorf("encode warning parameters: %w", err)
			}
			texts, err := json.Marshal(a.Texts)
			if err != nil {
				return fmt.Errorf("encode warning texts: %w", err)
			}
			batch.Queue(
				`INSERT INTO warnings (id, root_id, event, severity, marine, sent_at, onset_at, expires_at, parameters, texts)
				 VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
				a.ID, a.RootID, a.Event, int(a.Severity), a.Marine(), a.Sent, a.Onset, a.Expires, params, texts,
			)
			for seq, area := range a.Areas {
				names, err := json.Marshal(area.Names)
				if err != nil {
					return fmt.Errorf("encode warning area names: %w", err)
				}
				rings, err := json.Marshal(area.Polygons)
				if err != nil {
					return fmt.Errorf("encode warning area rings: %w", err)
				}
				batch.Queue(
					`INSERT INTO warning_areas (warning_id, seq, names, geocode_kind, geocode, rings, geom)
					 VALUES ($1, $2, $3, $4, $5, $6,
					         ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_GeomFromText($7, 4326)), 3))::geography)`,
					a.ID, seq, names, area.GeocodeKind, area.Geocode, rings, multiPolygonWKT(area.Polygons),
				)
			}
		}
		if err := tx.SendBatch(ctx, batch).Close(); err != nil {
			return fmt.Errorf("insert warnings: %w", err)
		}
		return nil
	})
}

func warningRoots(ctx context.Context, tx pgx.Tx) (map[string]string, error) {
	rows, err := tx.Query(ctx, `SELECT id, root_id FROM warnings`)
	if err != nil {
		return nil, fmt.Errorf("warning roots: %w", err)
	}
	defer rows.Close()
	known := map[string]string{}
	for rows.Next() {
		var id, root string
		if err := rows.Scan(&id, &root); err != nil {
			return nil, fmt.Errorf("scan warning root: %w", err)
		}
		known[id] = root
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("warning roots: %w", err)
	}
	return known, nil
}

// multiPolygonWKT writes rings of flat lat, lon pairs as a WKT multipolygon,
// which wants lon lat.
func multiPolygonWKT(rings [][]float64) string {
	var b strings.Builder
	b.WriteString("MULTIPOLYGON(")
	for i, ring := range rings {
		if i > 0 {
			b.WriteByte(',')
		}
		b.WriteString("((")
		for j := 0; j+1 < len(ring); j += 2 {
			if j > 0 {
				b.WriteByte(',')
			}
			b.WriteString(strconv.FormatFloat(ring[j+1], 'f', -1, 64))
			b.WriteByte(' ')
			b.WriteString(strconv.FormatFloat(ring[j], 'f', -1, 64))
		}
		b.WriteString("))")
	}
	b.WriteByte(')')
	return b.String()
}

const warningColumns = `w.id, w.root_id, w.event, w.severity, w.sent_at, w.onset_at, w.expires_at, w.parameters, w.texts`

func scanWarning(row pgx.Row, extra ...any) (warnings.Alert, error) {
	var a warnings.Alert
	var severity int
	var params, texts []byte
	dest := append([]any{&a.ID, &a.RootID, &a.Event, &severity, &a.Sent, &a.Onset, &a.Expires, &params, &texts}, extra...)
	if err := row.Scan(dest...); err != nil {
		return a, fmt.Errorf("scan warning: %w", err)
	}
	a.Severity = warnings.Severity(severity)
	if err := json.Unmarshal(params, &a.Parameters); err != nil {
		return a, fmt.Errorf("decode warning parameters: %w", err)
	}
	if err := json.Unmarshal(texts, &a.Texts); err != nil {
		return a, fmt.Errorf("decode warning texts: %w", err)
	}
	return a, nil
}

// WarningsAt returns the unexpired warnings for a place: those with an area
// containing it, and marine ones with an area within marineRadius meters.
// Each carries the names of its nearest matching area.
func (s *Store) WarningsAt(ctx context.Context, lat, lon, marineRadius float64) ([]warnings.PlaceWarning, error) {
	rows, err := s.pool.Query(ctx,
		`WITH place AS (SELECT ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography AS geom)
		 SELECT DISTINCT ON (w.id) `+warningColumns+`, a.names
		 FROM warnings w
		 JOIN warning_areas a ON a.warning_id = w.id
		 CROSS JOIN place
		 WHERE w.expires_at > NOW()
		   AND ST_DWithin(a.geom, place.geom, CASE WHEN w.marine THEN $3::float8 ELSE 0 END)
		 ORDER BY w.id, ST_Distance(a.geom, place.geom), a.seq`,
		lon, lat, marineRadius,
	)
	if err != nil {
		return nil, fmt.Errorf("warnings at place: %w", err)
	}
	defer rows.Close()
	var out []warnings.PlaceWarning
	for rows.Next() {
		var names []byte
		a, err := scanWarning(rows, &names)
		if err != nil {
			return nil, err
		}
		p := warnings.PlaceWarning{Alert: a}
		if err := json.Unmarshal(names, &p.AreaNames); err != nil {
			return nil, fmt.Errorf("decode warning area names: %w", err)
		}
		out = append(out, p)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("warnings at place: %w", err)
	}
	return out, nil
}

// ActiveWarnings returns every unexpired warning with its areas.
func (s *Store) ActiveWarnings(ctx context.Context) ([]warnings.Alert, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT `+warningColumns+`, a.names, a.geocode_kind, a.geocode, a.rings
		 FROM warnings w
		 JOIN warning_areas a ON a.warning_id = w.id
		 WHERE w.expires_at > NOW()
		 ORDER BY w.id, a.seq`,
	)
	if err != nil {
		return nil, fmt.Errorf("active warnings: %w", err)
	}
	defer rows.Close()
	var out []warnings.Alert
	for rows.Next() {
		var area warnings.Area
		var names, rings []byte
		a, err := scanWarning(rows, &names, &area.GeocodeKind, &area.Geocode, &rings)
		if err != nil {
			return nil, err
		}
		if err := json.Unmarshal(names, &area.Names); err != nil {
			return nil, fmt.Errorf("decode warning area names: %w", err)
		}
		if err := json.Unmarshal(rings, &area.Polygons); err != nil {
			return nil, fmt.Errorf("decode warning area rings: %w", err)
		}
		if n := len(out); n == 0 || out[n-1].ID != a.ID {
			out = append(out, a)
		}
		out[len(out)-1].Areas = append(out[len(out)-1].Areas, area)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("active warnings: %w", err)
	}
	return out, nil
}
