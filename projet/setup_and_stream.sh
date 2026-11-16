#!/usr/bin/env bash
set -e

echo "=========================================="
echo " 1. Initialisation des extensions et tables"
echo "=========================================="

echo "--> Configuration de TimescaleDB (Port 5433)..."
docker exec -i tsdb_timescale psql -U postgres -d devops -c "
CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;
"

echo "--> Initialisation du schéma PostgreSQL Baseline (Port 5432)..."
docker exec -i tsdb_postgres psql -U postgres -d devops -c "
CREATE TABLE IF NOT EXISTS cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);
CREATE INDEX IF NOT EXISTS idx_cpu_host_time ON cpu(host, time DESC);"

echo "--> Initialisation du schéma TimescaleDB Hypertable (Port 5433)..."
docker exec -i tsdb_timescale psql -U postgres -d devops -c "
CREATE TABLE IF NOT EXISTS cpu (
    time TIMESTAMPTZ NOT NULL,
    host TEXT NOT NULL,
    region TEXT NOT NULL,
    usage_user DOUBLE PRECISION,
    usage_system DOUBLE PRECISION,
    usage_idle DOUBLE PRECISION
);
SELECT create_hypertable('cpu', 'time', if_not_exists => TRUE);
CREATE INDEX IF NOT EXISTS idx_cpu_host_time ON cpu(host, time DESC);"

echo ""
echo "=========================================="
echo " 2. Compilation des outils TSBS          "
echo "=========================================="
if [ ! -d "tsbs" ]; then
    git clone https://github.com/timescale/tsbs.git
fi

echo "--> Compilation du générateur et de tsbs_load_timescaledb..."
(cd tsbs/cmd/tsbs_generate_data && go build -o tsbs_generate_data)
(cd tsbs/cmd/tsbs_load_timescaledb && go build -o tsbs_load_timescaledb)

GEN_BIN="./tsbs/cmd/tsbs_generate_data/tsbs_generate_data"
LOAD_PG="./tsbs/cmd/tsbs_load_timescaledb/tsbs_load_timescaledb"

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

    echo "[1/3] Direct Stream -> InfluxDB 2.7 (format influx)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="influx" \
    | docker exec -i tsdb_influx influx write \
      --bucket devops \
      --org ulb \
      --token super-secret-admin-token \
      --format lp

    echo "[2/3] Direct Stream -> TimescaleDB (Port 5433, Hypertable)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="timescaledb" \
    | $LOAD_PG --host="localhost" --port="5433" --user="postgres" --pass="password" \
      --admin-db-name="postgres" --db-name="devops" --postgres="sslmode=disable" \
      --create-metrics-table=false --use-hypertable=true --do-create-db=false --do-abort-on-exist=false

    echo "[3/3] Direct Stream -> PostgreSQL Baseline (Port 5432, Standard Table)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="timescaledb" \
    | $LOAD_PG --host="localhost" --port="5432" --user="postgres" --pass="password" \
      --admin-db-name="postgres" --db-name="devops" --postgres="sslmode=disable" \
      --create-metrics-table=false --use-hypertable=false --do-create-db=false --do-abort-on-exist=false
}

# Injection progressive (10K, 100K, 1M)
load_scale_on_the_fly 100 "2026-01-01T01:00:00Z" "10K"
load_scale_on_the_fly 1000 "2026-01-01T01:00:00Z" "100K"
load_scale_on_the_fly 1000 "2026-01-01T10:00:00Z" "1M"

echo ""
echo "=========================================="
echo " Tout est injecté à 100 % sans erreur !  "
echo "=========================================="