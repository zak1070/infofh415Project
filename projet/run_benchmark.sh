#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Capture the scale argument (default to 'unknown' if not provided)
SCALE=${1:-"unknown"}
CSV_FILE="${SCRIPT_DIR}/summary_queries.csv"

# Function to execute a query 6 times, calculate average (ignoring run 1), and save to CSV
run_query() {
    local db_name=$1
    local query_name=$2
    local exec_cmd=$3

    echo "================================================="
    echo " DB: $db_name | Query: $query_name"
    echo "================================================="
    
    total_time=0
    
    for i in {1..6}; do
        start=$(date +%s%3N)
        
        # Execute the command, hiding the data output
        eval "$exec_cmd" > /dev/null
        
        end=$(date +%s%3N)
        duration=$((end - start))
        
        if [ $i -eq 1 ]; then
            echo "  Run 1 (Cold cache ignored) : ${duration} ms"
        else
            echo "  Run $i : ${duration} ms"
            total_time=$((total_time + duration))
        fi
    done
    
    avg_time=$((total_time / 5))
    echo "  -> AVERAGE TIME (Runs 2 to 6) : ${avg_time} ms"
    
    # Write result directly to the CSV file
    echo "$SCALE,$db_name,$query_name,$avg_time" >> "$CSV_FILE"
    echo ""
}

echo "Starting performance tests for scale: $SCALE ..."
echo ""

# --- 1. BENCHMARK : UPDATE ---
Q_PG_UPD="docker exec -i tsdb_postgres psql -U postgres -d devops -c \"UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';\""
Q_TS_UPD="docker exec -i tsdb_timescale psql -U postgres -d devops -c \"UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';\""
# InfluxDB Fix: Added region tag to ensure exact series match for Upsert
Q_INX_UPD="echo 'cpu,hostname=host_0,region=eu-central-1 usage_user=99i 1767225600000000000' | docker exec -i tsdb_influx influx write --bucket devops --org ulb --token super-secret-admin-token --format lp"

run_query "PostgreSQL" "update-single" "$Q_PG_UPD"
run_query "TimescaleDB" "update-single" "$Q_TS_UPD"
run_query "InfluxDB" "update-single" "$Q_INX_UPD"


# --- 2. BENCHMARK : cpu-max-all-1 ---
Q_PG_MAX="docker exec -i tsdb_postgres psql -U postgres -d devops -c \"SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';\""
Q_TS_MAX="docker exec -i tsdb_timescale psql -U postgres -d devops -c \"SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';\""
Q_INX_MAX="docker exec -i tsdb_influx influx query --org ulb --token super-secret-admin-token 'from(bucket:\"devops\") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == \"cpu\" and r._field == \"usage_user\") |> max()'"

run_query "PostgreSQL" "cpu-max-all-1" "$Q_PG_MAX"
run_query "TimescaleDB" "cpu-max-all-1" "$Q_TS_MAX"
run_query "InfluxDB" "cpu-max-all-1" "$Q_INX_MAX"


# --- 3. BENCHMARK : lastpoint ---
Q_PG_LAST="docker exec -i tsdb_postgres psql -U postgres -d devops -c \"SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;\""
Q_TS_LAST="docker exec -i tsdb_timescale psql -U postgres -d devops -c \"SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;\""
Q_INX_LAST="docker exec -i tsdb_influx influx query --org ulb --token super-secret-admin-token 'from(bucket:\"devops\") |> range(start:0) |> filter(fn: (r) => r._measurement == \"cpu\" and r._field == \"usage_user\") |> last()'"

run_query "PostgreSQL" "lastpoint" "$Q_PG_LAST"
run_query "TimescaleDB" "lastpoint" "$Q_TS_LAST"
run_query "InfluxDB" "lastpoint" "$Q_INX_LAST"


# --- 4. BENCHMARK : double-groupby-all ---
Q_PG_GROUP="docker exec -i tsdb_postgres psql -U postgres -d devops -c \"SELECT date_trunc('minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;\""
Q_TS_GROUP="docker exec -i tsdb_timescale psql -U postgres -d devops -c \"SELECT time_bucket('1 minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;\""
Q_INX_GROUP="docker exec -i tsdb_influx influx query --org ulb --token super-secret-admin-token 'from(bucket:\"devops\") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == \"cpu\" and r._field == \"usage_user\") |> aggregateWindow(every: 1m, fn: mean) |> group(columns: [\"region\"])'"

run_query "PostgreSQL" "double-groupby-all" "$Q_PG_GROUP"
run_query "TimescaleDB" "double-groupby-all" "$Q_TS_GROUP"
run_query "InfluxDB" "double-groupby-all" "$Q_INX_GROUP"

echo "Benchmark completed for scale: $SCALE!"
