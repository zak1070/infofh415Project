-- Connexion à la base devops sur le port 5432
DROP TABLE IF EXISTS cpu CASCADE;

CREATE TABLE cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);

-- Index B-Tree classique sur le timestamp et l'hôte
CREATE INDEX idx_cpu_host_time ON cpu(host, time DESC);