#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CSV_FILE="${SCRIPT_DIR}/summary_queries.csv"
echo "scale,db,query_type,avg_time_ms" > "$CSV_FILE"

SCALES=("1k" "10k" "100k" "1m")

for scale in "${SCALES[@]}"; do
    echo "--- Scale $scale ---"
    ./setup_and_stream.sh "$scale"
    ./run_benchmark.sh "$scale"
done

echo "Benchmark completed. Results written to $CSV_FILE"

