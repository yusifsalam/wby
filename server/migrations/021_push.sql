CREATE TABLE IF NOT EXISTS push_devices (
    token       TEXT PRIMARY KEY,
    environment TEXT NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS push_places (
    token            TEXT NOT NULL REFERENCES push_devices (token) ON DELETE CASCADE,
    place_id         TEXT NOT NULL,
    seq              INTEGER NOT NULL,
    name             TEXT NOT NULL,
    lat              DOUBLE PRECISION NOT NULL,
    lon              DOUBLE PRECISION NOT NULL,
    geom             GEOGRAPHY(POINT, 4326) NOT NULL,
    warning_severity SMALLINT,
    warning_marine   BOOLEAN NOT NULL DEFAULT FALSE,
    rain_start       BOOLEAN NOT NULL DEFAULT FALSE,
    rain_stop        BOOLEAN NOT NULL DEFAULT FALSE,
    aurora_level     SMALLINT,
    summary_minute   SMALLINT,
    PRIMARY KEY (token, place_id)
);

CREATE INDEX IF NOT EXISTS idx_push_places_geom ON push_places USING GIST (geom);

CREATE TABLE IF NOT EXISTS push_sent (
    token   TEXT NOT NULL REFERENCES push_devices (token) ON DELETE CASCADE,
    kind    TEXT NOT NULL,
    key     TEXT NOT NULL,
    level   SMALLINT NOT NULL DEFAULT 0,
    sent_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (token, kind, key)
);
