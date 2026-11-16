#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

TARGET_SCALE="${1:-1k}"

AWK_BIN="awk"
if command -v gawk >/dev/null 2>&1; then
    AWK_BIN="gawk"
fi

echo "=========================================="
echo " 1. Démarrage et attente des services     "
echo "=========================================="
docker compose up -d

wait_for_pg() {
    local container="$1"
    for _ in $(seq 1 30); do
        if docker exec "$container" pg_isready -U postgres -d devops >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done
    echo "Erreur : $container n'est pas prêt." >&2
    return 1
}

wait_for_influx() {
    for _ in $(seq 1 30); do
        if docker exec tsdb_influx influx ping >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done
    echo "Erreur : tsdb_influx n'est pas prêt." >&2
    return 1
}

wait_for_pg tsdb_postgres
wait_for_pg tsdb_timescale
wait_for_influx
echo "--> PostgreSQL (5432), TimescaleDB (5433) et InfluxDB (8086) sont prêts."

reset_databases() {
    echo "--> Réinitialisation des bases (PostgreSQL, TimescaleDB, InfluxDB)..."
    docker exec -i tsdb_postgres psql -U postgres -d devops -v ON_ERROR_STOP=1 < sql/init_postgres.sql >/dev/null
    docker exec -i tsdb_timescale psql -U postgres -d devops -v ON_ERROR_STOP=1 < sql/init_timescale.sql >/dev/null
    docker exec tsdb_influx influx bucket delete \
        --name devops --org ulb --token super-secret-admin-token >/dev/null 2>&1 || true
    docker exec tsdb_influx influx bucket create \
        --name devops --org ulb --token super-secret-admin-token --retention 0 >/dev/null
}

echo ""
echo "=========================================="
echo " 2. Compilation de tsbs_generate_data     "
echo "=========================================="
if [ ! -f "tsbs/go.mod" ]; then
    rm -rf tsbs
    if ! git clone --depth 1 https://github.com/timescale/tsbs.git tsbs; then
        if command -v git.exe >/dev/null 2>&1; then
            echo "--> Repli sur git.exe pour le clonage..."
            rm -rf tsbs
            git.exe clone --depth 1 https://github.com/timescale/tsbs.git tsbs
        else
            exit 1
        fi
    fi
fi

GEN_BIN="./tsbs/cmd/tsbs_generate_data/tsbs_generate_data"
if [ ! -x "$GEN_BIN" ]; then
    echo "--> Compilation du générateur..."
    if command -v go >/dev/null 2>&1; then
        (cd tsbs/cmd/tsbs_generate_data && go build -buildvcs=false -o tsbs_generate_data)
    else
        echo "--> Go absent localement, compilation via conteneur golang:1.22-alpine..."
        MSYS_NO_PATHCONV=1 docker run --rm \
            -v "$SCRIPT_DIR/tsbs:/src" \
            -w /src/cmd/tsbs_generate_data \
            golang:1.22-alpine go build -buildvcs=false -o tsbs_generate_data
    fi
fi

mkdir -p datasets

echo ""
echo "=========================================="
echo " 3. Génération légère (1K sur disque)     "
echo "=========================================="
if [ ! -f "datasets/devops_1k.txt" ]; then
    echo "--> Sauvegarde de 1K dans datasets/devops_1k.txt..."
    $GEN_BIN --use-case="cpu-only" --seed=123 --scale=10 \
        --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="2026-01-01T00:16:40Z" \
        --log-interval="10s" --format="influx" > datasets/devops_1k.txt
else
    echo "--> datasets/devops_1k.txt déjà présent (conservé)."
fi

echo ""
echo "=========================================="
echo " 4. Injection Directe en Streaming (Pipe) "
echo "=========================================="

# Conversion Influx Line Protocol (cpu) -> TSV pour PostgreSQL / TimescaleDB COPY
INFLUX_TO_TSV='
BEGIN { OFS = "\t" }
/^cpu,/ {
    sub(/\r$/, "")
    nt = split($1, tags, ",")
    host = ""; region = ""
    for (i = 2; i <= nt; i++) {
        if (tags[i] ~ /^hostname=/) host = substr(tags[i], 10)
        else if (tags[i] ~ /^region=/) region = substr(tags[i], 8)
    }
    nf = split($2, fields, ",")
    u_user = ""; u_sys = ""; u_idle = ""
    for (i = 1; i <= nf; i++) {
        if (fields[i] ~ /^usage_user=/) { u_user = substr(fields[i], 12); sub(/i$/, "", u_user) }
        else if (fields[i] ~ /^usage_system=/) { u_sys = substr(fields[i], 14); sub(/i$/, "", u_sys) }
        else if (fields[i] ~ /^usage_idle=/) { u_idle = substr(fields[i], 12); sub(/i$/, "", u_idle) }
    }
    ts = $3
    sec = substr(ts, 1, length(ts) - 9) + 0
    nsec = substr(ts, length(ts) - 8)
    if (sec != prev_sec) {
        prev_sec = sec
        prev_dt = strftime("%Y-%m-%d %H:%M:%S", sec, 1)
    }
    print prev_dt "." nsec "+00", host, region, u_user, u_sys, u_idle
}'

load_scale_on_the_fly() {
    local scale=$1
    local t_end=$2
    local label=$3

    echo "------------------------------------------"
    echo "  Injection Streaming : Échelle $label    "
    echo "------------------------------------------"

    reset_databases

    echo "[1/3] Direct Stream -> InfluxDB 2.7 (Port 8086)..."
    local t0 t1
    t0=$(date +%s%3N)
    $GEN_BIN --use-case="cpu-only" --seed=123 --scale="$scale" \
        --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
        --log-interval="10s" --format="influx" \
    | docker exec -i tsdb_influx influx write \
        --bucket devops \
        --org ulb \
        --token super-secret-admin-token \
        --format lp
    t1=$(date +%s%3N)
    echo "    InfluxDB OK ($((t1 - t0)) ms)"

    echo "[2/3] Direct Stream -> TimescaleDB (Port 5433)..."
    t0=$(date +%s%3N)
    $GEN_BIN --use-case="cpu-only" --seed=123 --scale="$scale" \
        --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
        --log-interval="10s" --format="influx" \
    | $AWK_BIN "$INFLUX_TO_TSV" \
    | docker exec -i tsdb_timescale psql -U postgres -d devops -v ON_ERROR_STOP=1 -c \
        "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"
    t1=$(date +%s%3N)
    echo "    TimescaleDB OK ($((t1 - t0)) ms)"

    echo "[3/3] Direct Stream -> PostgreSQL Baseline (Port 5432)..."
    t0=$(date +%s%3N)
    $GEN_BIN --use-case="cpu-only" --seed=123 --scale="$scale" \
        --timestamp-start="2026-01-01T00:00:00Z" --timestamp-end="$t_end" \
        --log-interval="10s" --format="influx" \
    | $AWK_BIN "$INFLUX_TO_TSV" \
    | docker exec -i tsdb_postgres psql -U postgres -d devops -v ON_ERROR_STOP=1 -c \
        "COPY cpu(time, host, region, usage_user, usage_system, usage_idle) FROM STDIN WITH (FORMAT csv, DELIMITER E'\t');"
    t1=$(date +%s%3N)
    echo "    PostgreSQL OK ($((t1 - t0)) ms)"

    local pg_cnt ts_cnt influx_cnt
    pg_cnt=$(docker exec tsdb_postgres psql -U postgres -d devops -tAc "SELECT COUNT(*) FROM cpu;")
    ts_cnt=$(docker exec tsdb_timescale psql -U postgres -d devops -tAc "SELECT COUNT(*) FROM cpu;")
    influx_cnt=$(docker exec tsdb_influx influx query --org ulb --token super-secret-admin-token \
        'from(bucket:"devops") |> range(start: 2025-01-01T00:00:00Z, stop: 2027-01-01T00:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> group() |> count()' --raw \
        | tr -d '\r' | awk -F',' 'NF>=6 && $6 ~ /^[0-9]+$/ {print $6}' | tail -n 1)
    echo "    Vérification [$label] -> PostgreSQL: $pg_cnt | TimescaleDB: $ts_cnt | InfluxDB: ${influx_cnt:-0}"
}

case "$TARGET_SCALE" in
    1k|1K)   load_scale_on_the_fly 10   "2026-01-01T00:16:40Z" "1K" ;;
    10k|10K)  load_scale_on_the_fly 100  "2026-01-01T00:16:40Z" "10K" ;;
    100k|100K) load_scale_on_the_fly 1000 "2026-01-01T00:16:40Z" "100K" ;;
    1m|1M)   load_scale_on_the_fly 1000 "2026-01-01T02:46:40Z" "1M" ;;
    all|ALL)
        load_scale_on_the_fly 10   "2026-01-01T00:16:40Z" "1K"
        load_scale_on_the_fly 100  "2026-01-01T00:16:40Z" "10K"
        load_scale_on_the_fly 1000 "2026-01-01T00:16:40Z" "100K"
        load_scale_on_the_fly 1000 "2026-01-01T02:46:40Z" "1M"
        ;;
    *)
        echo "Usage: $0 [1k|10k|100k|1m|all]" >&2
        exit 1
        ;;
esac

echo ""
echo "=========================================="
echo " Injection 100% terminée sans erreur !   "
echo "=========================================="
