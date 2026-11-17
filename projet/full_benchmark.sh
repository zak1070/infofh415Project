#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "================================================="
echo " Starting Full Benchmark (1K -> 1M)              "
echo "================================================="

# Initialize the CSV file with headers
CSV_FILE="${SCRIPT_DIR}/summary_queries.csv"
echo "scale,db,query_type,avg_time_ms" > "$CSV_FILE"

# Loop over the 4 scales required by the project
SCALES=("1k" "10k" "100k" "1m")

for scale in "${SCALES[@]}"; do
    echo "-------------------------------------------------"
    echo " STEP: Cleaning and Injecting Data ($scale)      "
    echo "-------------------------------------------------"
    ./setup_and_stream.sh "$scale"
    
    echo "-------------------------------------------------"
    echo " STEP: Running Measurements for $scale           "
    echo "-------------------------------------------------"
    # Pass the scale to the benchmark script so it writes to the CSV correctly
    ./run_benchmark.sh "$scale"
    
    echo "-> Results for $scale added to $CSV_FILE"
    echo ""
done

echo "Full benchmark completed! Open $CSV_FILE to see the structured results."
