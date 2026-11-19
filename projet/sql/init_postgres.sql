DROP TABLE IF EXISTS cpu CASCADE;

CREATE TABLE cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);

CREATE INDEX idx_cpu_host_time ON cpu(host, time DESC);
CREATE INDEX idx_cpu_time ON cpu(time DESC);
