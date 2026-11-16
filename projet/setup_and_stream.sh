#!/usr/bin/env bash
set -e

echo "=========================================="
echo " 1. Initialisation des extensions et tables"
echo "=========================================="

echo "--> Configuration de TimescaleDB (Port 5433)..."
docker exec -i tsdb_timescale psql -U postgres -d devops -c "
CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;
"

echo "--> Réinitialisation des tables..."
docker exec -i tsdb_postgres psql -U postgres -d devops -c "
DROP TABLE IF EXISTS cpu CASCADE;
CREATE TABLE cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);
CREATE INDEX idx_cpu_host_time ON cpu(host, time DESC);"

docker exec -i tsdb_timescale psql -U postgres -d devops -c "
DROP TABLE IF EXISTS cpu CASCADE;
CREATE TABLE cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);
SELECT create_hypertable('cpu', 'time');
CREATE INDEX idx_cpu_host_time ON cpu(host, time DESC);"

echo ""
echo "=========================================="
echo " 2. Compilation de tsbs_generate_data     "
echo "=========================================="
if [ ! -d "tsbs" ]; then
    git clone https://github.com/timescale/tsbs.git
fi

echo "--> Compilation du générateur..."
(cd tsbs/cmd/tsbs_generate_data && go build -o tsbs_generate_data)

GEN_BIN="./tsbs/cmd/tsbs_generate_data/tsbs_generate_data"

mkdir -p datasets

echo ""
echo "=========================================="
echo " 3. Génération légère (1K sur disque)     "
echo "=========================================="
echo "--> Sauvegarde de 1K dans datasets/devops_1k.txt..."
$GEN_BIN --use-case="devops" --seed=123 --scale=10 \
  --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="2026-01-01T01:00:00Z" \
  --log-interval="10s" --format="influx" > datasets/devops_1k.txt

echo ""
echo "=========================================="
echo " 4. Injection Directe en Streaming (Pipe) "
echo "=========================================="

load_scale_on_the_fly() {
    local scale=$1
    local t_end=$2
    local label=$3

    echo "------------------------------------------"
    echo "  Injection Streaming : Échelle $label    "
    echo "------------------------------------------"

    echo "[1/3] Direct Stream -> InfluxDB 2.7 (Port 8086)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="influx" \
    | docker exec -i tsdb_influx influx write \
      --bucket devops \
      --org ulb \
      --token super-secret-admin-token \
      --format lp

    echo "[2/3] Direct Stream -> TimescaleDB (Port 5433)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="influx" \
    | awk 'BEGIN {FS="[ ,=]"; OFS="\t"} /^cpu/ {print $7, $3, $5, $9, $11, $13}' \
    | docker exec -i tsdb_timescale psql -U postgres -d devops -c \
      "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"

    echo "[3/3] Direct Stream -> PostgreSQL Baseline (Port 5432)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="influx" \
    | awk 'BEGIN {FS="[ ,=]"; OFS="\t"} /^cpu/ {print $7, $3, $5, $9, $11, $13}' \
    | docker exec -i tsdb_postgres psql -U postgres -d devops -c \
      "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"
}

# Injection des 3 échelles (10K, 100K, 1M)
load_scale_on_the_fly 100 "2026-01-01T01:00:00Z" "10K"
load_scale_on_the_fly 1000 "2026-01-01T01:00:00Z" "100K"
load_scale_on_the_fly 1000 "2026-01-01T10:00:00Z" "1M"

echo ""
echo "=========================================="
echo " Injection 100% terminée sans erreur !   "
echo "=========================================="