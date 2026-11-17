#!/usr/bin/env bash
set -e

echo "================================================="
echo " Starting Full Benchmark (1K -> 1M)              "
echo "================================================="

# Loop over the 4 scales required by the project
SCALES=("1k" "10k" "100k" "1m")

for scale in "${SCALES[@]}"; do
    echo "-------------------------------------------------"
    echo " STEP: Cleaning and Injecting Data ($scale)      "
    echo "-------------------------------------------------"
    # Call your Day 1 script to load the data
    ./setup_and_stream.sh $scale
    
    echo "-------------------------------------------------"
    echo " STEP: Running Measurements for $scale           "
    echo "-------------------------------------------------"
    # Redirect the output to a text file specific to the scale
    ./run_benchmark.sh > "results_${scale}.txt"
    
    echo "-> Results for $scale saved in results_${scale}.txt"
    echo ""
done

echo "Full benchmark completed! Ready for CSV extraction on Day 3."