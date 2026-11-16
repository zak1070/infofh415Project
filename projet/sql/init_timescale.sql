-- Connexion à la base devops sur le port 5433
CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;

DROP TABLE IF EXISTS cpu CASCADE;

CREATE TABLE cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);

-- Conversion en Hypertable (partitionnement temporel automatique)
SELECT create_hypertable('cpu', 'time');

-- Index B-Tree composite optimisé Hypertable
CREATE INDEX idx_cpu_host_time ON cpu(host, time DESC);
