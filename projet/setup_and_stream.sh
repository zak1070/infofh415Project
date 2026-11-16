#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "=========================================="
echo " 1. Initialisation des extensions et tables"
echo "=========================================="

echo "--> Configuration de TimescaleDB (Port 5433)..."
docker exec -i tsdb_timescale psql -U postgres -d devops -c "
CREATE EXTENSION IF NOT EXISTS timescaledb CASCADE;
"

echo "--> Réinitialisation des tables PostgreSQL & TimescaleDB..."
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

echo "--> Réinitialisation des données InfluxDB (Bucket devops)..."
docker exec -i tsdb_influx influx delete \
  --bucket devops \
  --org ulb \
  --token super-secret-admin-token \
  --start 1970-01-01T00:00:00Z \
  --stop 2035-01-01T00:00:00Z 2>/dev/null || true

echo ""
echo "=========================================="
echo " 2. Compilation de tsbs_generate_data     "
echo "=========================================="

GEN_BIN="./tsbs/cmd/tsbs_generate_data/tsbs_generate_data"

if [ ! -f "$GEN_BIN" ]; then
    if [ ! -d "tsbs" ] || [ -z "$(ls -A tsbs 2>/dev/null)" ]; then
        echo "--> Clonage de TSBS..."
        git clone --depth 1 https://github.com/timescale/tsbs.git tsbs
    fi

    echo "--> Compilation du générateur..."
    if command -v go >/dev/null 2>&1; then
        (cd tsbs/cmd/tsbs_generate_data && go build -o tsbs_generate_data)
    else
        echo "--> 'go' non présent sur l'hôte, compilation via conteneur Docker golang:1.22-alpine..."
        docker run --rm -v "${SCRIPT_DIR}/tsbs:/src" -w /src/cmd/tsbs_generate_data golang:1.22-alpine go build -o tsbs_generate_data
    fi
fi

if [ ! -f "$GEN_BIN" ]; then
    echo "ERREUR: Impossible de trouver ou compiler $GEN_BIN"
    exit 1
fi

mkdir -p datasets

echo ""
echo "=========================================="
echo " 3. Injection Directe en Streaming (Pipe) "
echo "=========================================="

load_scale_on_the_fly() {
    local scale=$1
    local t_end=$2
    local label=$3

    echo "------------------------------------------"
    echo "  Injection Streaming : Échelle $label    "
    echo "------------------------------------------"

    # Fichier temporaire ou pipe pour le scale
    # On génère le flux influx
    local tmp_file="datasets/devops_${label,,}.txt"

    echo "--> Génération des données TSBS ($label)..."
    $GEN_BIN --use-case="devops" --seed=123 --scale=$scale \
      --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
      --log-interval="10s" --format="influx" | tr -d '\r' > "$tmp_file"

    echo "[1/3] Stream -> InfluxDB 2.7 (Port 8086)..."
    docker exec -i tsdb_influx influx write \
      --bucket devops \
      --org ulb \
      --token super-secret-admin-token \
      --format lp < "$tmp_file"

    echo "[2/3] Stream -> TimescaleDB (Port 5433)..."
    python3 lp_to_csv.py < "$tmp_file" \
    | docker exec -i tsdb_timescale psql -U postgres -d devops -c \
      "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"

    echo "[3/3] Stream -> PostgreSQL Baseline (Port 5432)..."
    python3 lp_to_csv.py < "$tmp_file" \
    | docker exec -i tsdb_postgres psql -U postgres -d devops -c \
      "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"

    echo "--> Vérification des comptages pour $label :"
    echo -n "    PostgreSQL : "
    docker exec -i tsdb_postgres psql -U postgres -d devops -t -A -c "SELECT count(*) FROM cpu;"
    echo -n "    TimescaleDB: "
    docker exec -i tsdb_timescale psql -U postgres -d devops -t -A -c "SELECT count(*) FROM cpu;"
}

# Mode d'exécution selon l'argument : 1k, 10k, 100k, 1m ou test (1k par défaut)
TARGET_SCALE="${1:-1k}"

case "$TARGET_SCALE" in
    1k|1K)
        load_scale_on_the_fly 10 "2026-01-01T01:00:00Z" "1K"
        ;;
    10k|10K)
        load_scale_on_the_fly 100 "2026-01-01T01:00:00Z" "10K"
        ;;
    100k|100K)
        load_scale_on_the_fly 1000 "2026-01-01T01:00:00Z" "100K"
        ;;
    1m|1M)
        load_scale_on_the_fly 1000 "2026-01-01T10:00:00Z" "1M"
        ;;
    all|ALL)
        load_scale_on_the_fly 10 "2026-01-01T01:00:00Z" "1K"
        load_scale_on_the_fly 100 "2026-01-01T01:00:00Z" "10K"
        load_scale_on_the_fly 1000 "2026-01-01T01:00:00Z" "100K"
        load_scale_on_the_fly 1000 "2026-01-01T10:00:00Z" "1M"
        ;;
    *)
        echo "Usage: $0 [1k|10k|100k|1m|all]"
        exit 1
        ;;
esac

echo ""
echo "=========================================="
echo " Injection terminée avec succès !        "
echo "=========================================="
