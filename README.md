# INFO-H-415 : Advanced Databases — Project

## Comparative Analysis and Benchmarking of Time Series Databases (TSDB)
### A Study of InfluxDB and TimescaleDB against the Relational Baseline PostgreSQL

* **Institution :** Université Libre de Bruxelles (ULB) — Master in Computer Science
* **Lecturer :** Prof. Esteban Zimányi
* **Academic Year :** 2025–2026
* **Group Members :**
  * **Subgroup A (Theory & InfluxDB) :** Zakaria M'Hamdi, Moncef Ghorafi
  * **Subgroup B (PostgreSQL Baseline, TimescaleDB & Benchmarking) :** Aymane El Homaidi, Wassim Turk

---

## 1. Overview and Architecture

This project investigates the foundations, storage engines, indexing mechanisms, and performance profiles of modern Time Series Databases compared to classical relational databases:
* **InfluxDB 2.7** (Native TSDB): LSM-based TSM storage engine, TSI inverted index, schemaless Line Protocol, and functional Flux query pipeline.
* **TimescaleDB 2.x** (Hybrid Relational TSDB): PostgreSQL 16 extension, hypertable abstraction, automatic 30-minute chunking, physical *Chunk Pruning*, and native `Custom Scan (SkipScan)` optimization.
* **PostgreSQL 16** (Relational Baseline): Monolithic row-oriented heap files, MVCC tuple versioning, and composite B-tree indexes.

The benchmark workload is adapted from the industry-standard **TSBS** (*Time Series Benchmark Suite*) and contextualized within a **Smart Water Metering** IoT infrastructure (modeled after *Vivaqua* in Brussels).

---

## 2. Repository Structure

```text
infofh415Project/
├── README.md                     # Project documentation and execution instructions
├── appendix/                     # Raw execution plans (EXPLAIN ANALYZE BUFFERS)
│   ├── chunk_pruning_analysis.txt
│   ├── explain_influx.txt
│   ├── explain_pg.txt
│   ├── explain_pg_lastpoint.txt
│   ├── explain_ts.txt
│   └── explain_ts_lastpoint.txt
├── projet/                       # Benchmarking suite and deployment scripts
│   ├── docker-compose.yml        # Multi-container isolated testbed (2 CPU, 4 GB RAM)
│   ├── setup_and_stream.sh       # Automated pipeline streaming and data loading
│   ├── benchmark_direct.py       # High-precision direct-socket benchmark harness
│   ├── run_all_scales.py         # Automated pipeline across 1K, 10K, 100K, and 1M
│   ├── plot_result.py            # High-resolution log-log scaling curve generation
│   ├── summary_queries_clean.csv # Raw benchmark results (warm mean ± std over 5 runs)
│   ├── queries_read.md           # Formal specification of all benchmark queries
│   └── sql/                      # DDL schema definitions for Postgres and TimescaleDB
│       ├── init_postgres.sql
│       └── init_timescale.sql
└── report/                       # Final written academic report
    ├── main.tex                  # LaTeX source code
    ├── references.bib            # BibTeX bibliography
    ├── figures/                  # Generated benchmark performance plots
    └── main.pdf                  # Compiled final PDF report (19 pages)
```

---

## 3. Reproduction Instructions

### 3.1 Prerequisites
* **Docker & Docker Compose** (tested with Docker Engine v27.2 on WSL2)
* **Python 3.10+** with the following packages:
  ```bash
  pip install psycopg2-binary influxdb-client pandas matplotlib seaborn
  ```
* **Utilities :** `bash`, `gawk`, `git`

### 3.2 Starting Database Engines
From the `projet/` directory, spin up the isolated database containers:
```bash
cd projet
docker compose up -d
```
All three containers are constrained under strict quotas: `cpus: '2.0'` and `memory: 4G`.

### 3.3 Running the End-to-End Benchmark
To stream datasets across all four scale factors (**1K, 10K, 100K, 1M**) and execute the benchmark harness (6 runs per query, cold run discarded, 5 warm runs averaged):
```bash
python run_all_scales.py
```
This script automatically:
1. Streams on-the-fly TSBS measurements for scale factors 1K, 10K, 100K, and 1M.
2. Ingests data into freshly initialized databases.
3. Runs the direct TCP socket benchmark (`update-single`, `cpu-max-all-1`, `lastpoint`, `double-groupby-all`).
4. Logs execution latencies ($\mu \pm \sigma$) into `summary_queries_clean.csv`.

### 3.4 Generating Scaling Figures
To generate the publication-ready log-log performance plots for the LaTeX report:
```bash
python plot_result.py
```
The resulting figures (`plot_*.png`) are automatically synchronized to `report/figures/`.

### 3.5 Compiling the LaTeX Report
From the `report/` directory:
```bash
cd ../report
pdflatex main.tex
bibtex main
pdflatex main.tex
pdflatex main.tex
```

---

## 4. Key Experimental Takeaways

1. **Skip Scan Algorithmic Speedup (`lastpoint` at 1M rows) :** TimescaleDB executes in **43.18 ms** vs. **217.08 ms** for vanilla PostgreSQL (**5.0× speedup**). Low-level `EXPLAIN (ANALYZE, BUFFERS)` profiling proves a **37× reduction in memory buffer touches** (26,927 vs. 1,007,973), skipping directly across host prefix keys.
2. **Physical Chunk Pruning (`cpu-max-all-1` at 1M rows) :** Automatic 30-minute chunking excludes 4 out of 6 chunks (**67% physical partition exclusion**), achieving **12.00 ms** vs. **21.58 ms** for PostgreSQL (**1.8× speedup**).
3. **Point Update Stability (`update-single`) :** Direct socket execution achieves sub-2ms latency (**1.38 ms** for PostgreSQL, **1.71 ms** for TimescaleDB), confirming $O(\log N)$ B-tree index lookup efficiency under MVCC tuple versioning.
4. **Capacity Planning Headroom :** Continuous single-node ingestion throughput reached **~93,197 rows/s** (TimescaleDB) and **~87,410 rows/s** (PostgreSQL), providing a **9× headroom** over the $10,000\text{ rows/s}$ required for an urban fleet of 100,000 smart water meters reporting at 10-second intervals.
