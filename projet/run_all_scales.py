import subprocess
import os
import sys

scales = ["1k", "10k", "100k", "1m"]

csv_file = "summary_queries_clean.csv"
if os.path.exists(csv_file):
    os.remove(csv_file)

with open(csv_file, "w") as f:
    f.write("scale,db,query_type,avg_time_ms,std_time_ms\n")

for sc in scales:
    print(f"\n==========================================")
    print(f"LOADING AND BENCHMARKING SCALE: {sc.upper()}")
    print(f"==========================================")
    
    # 1. Load scale
    cmd_load = ["bash", "-c", f"./setup_and_stream.sh {sc}"]
    p = subprocess.run(cmd_load, capture_output=True, text=True)
    if p.returncode != 0:
        print(f"Error loading {sc}:\n{p.stderr}")
        sys.exit(1)
    print(p.stdout)
    
    # 2. Run clean benchmark
    cmd_bench = [sys.executable, "benchmark_direct.py", sc]
    p_b = subprocess.run(cmd_bench, text=True)
    if p_b.returncode != 0:
        print(f"Error benchmarking {sc}")
        sys.exit(1)

print("\nAll scales successfully benchmarked and recorded in summary_queries_clean.csv!")
