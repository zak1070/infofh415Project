# Benchmark Queries

## 1. update-single
- **PostgreSQL / TimescaleDB:**
  ```sql
  UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';
  ```
- **InfluxDB:**
  ```text
  cpu,hostname=host_0,region=eu-central-1 usage_user=99i 1767225600000000000
  ```

## 2. cpu-max-all-1
- **PostgreSQL / TimescaleDB:**
  ```sql
  SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';
  ```
- **InfluxDB:**
  ```flux
  from(bucket:"devops")
    |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> max()
  ```

## 3. lastpoint
- **PostgreSQL / TimescaleDB:**
  ```sql
  SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;
  ```
- **InfluxDB:**
  ```flux
  from(bucket:"devops")
    |> range(start: 0)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> last()
  ```

## 4. double-groupby-all
- **PostgreSQL:**
  ```sql
  SELECT date_trunc('minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;
  ```
- **TimescaleDB:**
  ```sql
  SELECT time_bucket('1 minute', time) AS minute, region, AVG(usage_user) FROM cpu GROUP BY minute, region;
  ```
- **InfluxDB:**
  ```flux
  from(bucket:"devops")
    |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z)
    |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user")
    |> aggregateWindow(every: 1m, fn: mean)
    |> group(columns: ["region"])
  ```
