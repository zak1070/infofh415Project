# TSBS Benchmark Queries

## 1. lastpoint (Last CPU value per host)
- **Postgres / Timescale:** 
  `SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;`
- **InfluxDB (Flux):** 
  `from(bucket:"devops") |> range(start:0) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> last()`

## 2. cpu-max-all-1 (Max CPU over 1 hour)
- **Postgres / Timescale:** 
  `SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';`
- **InfluxDB (Flux):** 
  `from(bucket:"devops") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> max()`

## 3. double-groupby-all (Average CPU per minute and per region)
- **Postgres:** 
  `SELECT date_trunc('minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;`
- **TimescaleDB (Optimized hypertable):** 
  `SELECT time_bucket('1 minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;`
- **InfluxDB (Flux):** 
  `from(bucket:"devops") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> aggregateWindow(every: 1m, fn: mean) |> group(columns: ["region"])`