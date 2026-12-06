CREATE TABLE IF NOT EXISTS air_quality_stations (
    fmisid INTEGER PRIMARY KEY,
    name   TEXT NOT NULL,
    geom   GEOGRAPHY(POINT, 4326) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_air_quality_stations_geom ON air_quality_stations USING GIST (geom);

CREATE TABLE IF NOT EXISTS air_quality_observations (
    fmisid      INTEGER NOT NULL REFERENCES air_quality_stations (fmisid) ON DELETE CASCADE,
    observed_at TIMESTAMPTZ NOT NULL,
    aqi         SMALLINT,
    pm25        DOUBLE PRECISION,
    pm10        DOUBLE PRECISION,
    no2         DOUBLE PRECISION,
    o3          DOUBLE PRECISION,
    so2         DOUBLE PRECISION,
    PRIMARY KEY (fmisid, observed_at)
);

CREATE INDEX IF NOT EXISTS idx_air_quality_observations_observed_at ON air_quality_observations (observed_at);
