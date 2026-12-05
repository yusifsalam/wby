CREATE TABLE IF NOT EXISTS aurora_rindex (
    station     TEXT NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL,
    r           DOUBLE PRECISION NOT NULL,
    PRIMARY KEY (station, observed_at)
);

CREATE INDEX IF NOT EXISTS idx_aurora_rindex_observed_at ON aurora_rindex (observed_at);
