package store

import (
	"context"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"wby/internal/airquality"
)

// UpsertAirQuality stores stations and their observed hours. A value FMI has
// withdrawn since an earlier fetch keeps its stored value.
func (s *Store) UpsertAirQuality(ctx context.Context, stations []airquality.StationObservations) error {
	batch := &pgx.Batch{}
	for _, st := range stations {
		batch.Queue(
			`INSERT INTO air_quality_stations (fmisid, name, geom)
			 VALUES ($1, $2, ST_SetSRID(ST_MakePoint($3, $4), 4326)::geography)
			 ON CONFLICT (fmisid) DO UPDATE SET name = EXCLUDED.name, geom = EXCLUDED.geom`,
			st.Station.FMISID, st.Station.Name, st.Station.Lon, st.Station.Lat,
		)
		for _, o := range st.Observations {
			var aqi *int
			if o.Index.Valid() {
				v := int(o.Index)
				aqi = &v
			}
			batch.Queue(
				`INSERT INTO air_quality_observations (fmisid, observed_at, aqi, pm25, pm10, no2, o3, so2)
				 VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
				 ON CONFLICT (fmisid, observed_at) DO UPDATE SET
				   aqi  = COALESCE(EXCLUDED.aqi, air_quality_observations.aqi),
				   pm25 = COALESCE(EXCLUDED.pm25, air_quality_observations.pm25),
				   pm10 = COALESCE(EXCLUDED.pm10, air_quality_observations.pm10),
				   no2  = COALESCE(EXCLUDED.no2, air_quality_observations.no2),
				   o3   = COALESCE(EXCLUDED.o3, air_quality_observations.o3),
				   so2  = COALESCE(EXCLUDED.so2, air_quality_observations.so2)`,
				st.Station.FMISID, o.Time, aqi, o.PM25, o.PM10, o.NO2, o.O3, o.SO2,
			)
		}
	}
	if batch.Len() == 0 {
		return nil
	}
	if err := s.pool.SendBatch(ctx, batch).Close(); err != nil {
		return fmt.Errorf("upsert air quality: %w", err)
	}
	return nil
}

// AirQualityNear returns the stations within radiusKm of the point that have
// published an index since the given time, nearest first, each with its
// newest indexed hour.
func (s *Store) AirQualityNear(ctx context.Context, lat, lon, radiusKm float64, since time.Time) ([]airquality.NearStation, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT st.fmisid, st.name, ST_Y(st.geom::geometry), ST_X(st.geom::geometry),
		        ST_Distance(st.geom, ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography) AS distance,
		        o.observed_at, o.aqi, o.pm25, o.pm10, o.no2, o.o3, o.so2
		 FROM air_quality_stations st
		 JOIN LATERAL (
		     SELECT observed_at, aqi, pm25, pm10, no2, o3, so2
		     FROM air_quality_observations
		     WHERE fmisid = st.fmisid AND observed_at >= $4 AND aqi IS NOT NULL
		     ORDER BY observed_at DESC
		     LIMIT 1
		 ) o ON TRUE
		 WHERE ST_DWithin(st.geom, ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography, $3)
		 ORDER BY distance`,
		lon, lat, radiusKm*1000, since,
	)
	if err != nil {
		return nil, fmt.Errorf("air quality near: %w", err)
	}
	defer rows.Close()

	var out []airquality.NearStation
	for rows.Next() {
		var ns airquality.NearStation
		var meters float64
		var aqi int
		if err := rows.Scan(&ns.FMISID, &ns.Name, &ns.Lat, &ns.Lon, &meters,
			&ns.Time, &aqi, &ns.PM25, &ns.PM10, &ns.NO2, &ns.O3, &ns.SO2); err != nil {
			return nil, fmt.Errorf("scan air quality station: %w", err)
		}
		ns.DistanceKm = meters / 1000
		ns.Index = airquality.Level(aqi)
		out = append(out, ns)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("air quality near: %w", err)
	}
	return out, nil
}

// AirQualityReadings returns each station's newest indexed hour from from to
// to, inclusive.
func (s *Store) AirQualityReadings(ctx context.Context, from, to time.Time) ([]airquality.Reading, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT DISTINCT ON (o.fmisid) o.fmisid, st.name, ST_Y(st.geom::geometry), ST_X(st.geom::geometry),
		        o.observed_at, o.aqi
		 FROM air_quality_observations o
		 JOIN air_quality_stations st ON st.fmisid = o.fmisid
		 WHERE o.observed_at BETWEEN $1 AND $2 AND o.aqi IS NOT NULL
		 ORDER BY o.fmisid, o.observed_at DESC`,
		from, to,
	)
	if err != nil {
		return nil, fmt.Errorf("air quality readings: %w", err)
	}
	defer rows.Close()

	var out []airquality.Reading
	for rows.Next() {
		var r airquality.Reading
		var aqi int
		if err := rows.Scan(&r.FMISID, &r.Name, &r.Lat, &r.Lon, &r.Time, &aqi); err != nil {
			return nil, fmt.Errorf("scan air quality reading: %w", err)
		}
		r.Index = airquality.Level(aqi)
		out = append(out, r)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("air quality readings: %w", err)
	}
	return out, nil
}

// PruneAirQuality deletes observations older than two days.
func (s *Store) PruneAirQuality(ctx context.Context) (int64, error) {
	tag, err := s.pool.Exec(ctx, `DELETE FROM air_quality_observations WHERE observed_at < NOW() - INTERVAL '2 days'`)
	if err != nil {
		return 0, fmt.Errorf("prune air quality: %w", err)
	}
	return tag.RowsAffected(), nil
}
