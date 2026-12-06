CREATE TABLE IF NOT EXISTS warnings (
    id         TEXT PRIMARY KEY,
    root_id    TEXT NOT NULL,
    event      TEXT NOT NULL,
    severity   SMALLINT NOT NULL,
    marine     BOOLEAN NOT NULL,
    sent_at    TIMESTAMPTZ NOT NULL,
    onset_at   TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    parameters JSONB NOT NULL,
    texts      JSONB NOT NULL
);

CREATE TABLE IF NOT EXISTS warning_areas (
    warning_id   TEXT NOT NULL REFERENCES warnings (id) ON DELETE CASCADE,
    seq          INTEGER NOT NULL,
    names        JSONB NOT NULL,
    geocode_kind TEXT NOT NULL,
    geocode      TEXT NOT NULL,
    rings        JSONB NOT NULL,
    geom         GEOGRAPHY(MULTIPOLYGON, 4326) NOT NULL,
    PRIMARY KEY (warning_id, seq)
);
