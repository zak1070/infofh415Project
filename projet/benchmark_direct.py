import time
import math
import sys
import psycopg2
from influxdb_client import InfluxDBClient, Point, WritePrecision
from influxdb_client.client.write_api import SYNCHRONOUS

def run_benchmark_for_scale(scale_name):
    print(f"\n==========================================")
    print(f"BENCHMARKING SCALE: {scale_name}")
    print(f"==========================================")
    
    conn_pg = psycopg2.connect(host="localhost", port=5432, user="postgres", password="password", dbname="devops")
    conn_ts = psycopg2.connect(host="localhost", port=5433, user="postgres", password="password", dbname="devops")
    
    influx_client = InfluxDBClient(url="http://localhost:8086", token="super-secret-admin-token", org="ulb")
    influx_query = influx_client.query_api()
    influx_write = influx_client.write_api(write_options=SYNCHRONOUS)
    
    # Pre-fetch exact tags of host_0 at 2026-01-01T00:00:00Z to ensure genuine in-place point update
    q_host0 = '''
    from(bucket: "devops")
      |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T00:00:01Z)
      |> filter(fn: (r) => r._measurement == "cpu" and r.hostname == "host_0" and r._field == "usage_user")
    '''
    res_h0 = influx_query.query(q_host0)
    host0_tags = {}
    if res_h0 and res_h0[0].records:
        rec = res_h0[0].records[0]
        host0_tags = {k: v for k, v in rec.values.items() if not k.startswith("_") and k not in ["result", "table"]}
    
    p_update = Point("cpu").time(1767225600000000000, WritePrecision.NS).field("usage_user", int(99))
    for k, v in host0_tags.items():
        p_update.tag(k, v)
        
    results = []
    
    # Operations
    operations = [
        ("update-single", {
            "PostgreSQL": lambda cur: (cur.execute("UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';"), conn_pg.commit()),
            "TimescaleDB": lambda cur: (cur.execute("UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';"), conn_ts.commit()),
            "InfluxDB": lambda: influx_write.write(bucket="devops", org="ulb", record=p_update)
        }),
        ("cpu-max-all-1", {
            "PostgreSQL": lambda cur: (cur.execute("SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';"), cur.fetchall()),
            "TimescaleDB": lambda cur: (cur.execute("SELECT MAX(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00';"), cur.fetchall()),
            "InfluxDB": lambda: list(influx_query.query(
                'from(bucket:"devops") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> max() |> group() |> max()'
            ))
        }),
        ("lastpoint", {
            "PostgreSQL": lambda cur: (cur.execute("SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;"), cur.fetchall()),
            "TimescaleDB": lambda cur: (cur.execute("SELECT DISTINCT ON (host) time, host, usage_user FROM cpu ORDER BY host, time DESC;"), cur.fetchall()),
            "InfluxDB": lambda: list(influx_query.query(
                'from(bucket:"devops") |> range(start: 2025-01-01T00:00:00Z, stop: 2027-01-01T00:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> last()'
            ))
        }),
        ("double-groupby-all", {
            "PostgreSQL": lambda cur: (cur.execute("SELECT date_trunc('minute', time) AS minute, region, AVG(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00' GROUP BY minute, region;"), cur.fetchall()),
            "TimescaleDB": lambda cur: (cur.execute("SELECT time_bucket('1 minute', time) AS minute, region, AVG(usage_user) FROM cpu WHERE time >= '2026-01-01 00:00:00+00' AND time < '2026-01-01 01:00:00+00' GROUP BY minute, region;"), cur.fetchall()),
            "InfluxDB": lambda: list(influx_query.query(
                'from(bucket:"devops") |> range(start: 2026-01-01T00:00:00Z, stop: 2026-01-01T01:00:00Z) |> filter(fn: (r) => r._measurement == "cpu" and r._field == "usage_user") |> group(columns: ["region"]) |> aggregateWindow(every: 1m, fn: mean)'
            ))
        })
    ]
    
    cur_pg = conn_pg.cursor()
    cur_ts = conn_ts.cursor()
    
    for op_name, engines in operations:
        for db_name, fn in engines.items():
            durations = []
            print(f"[{scale_name}] {db_name} - {op_name}...", end=" ", flush=True)
            for run_idx in range(6):
                t0 = time.perf_counter()
                if db_name == "PostgreSQL":
                    res = fn(cur_pg)
                elif db_name == "TimescaleDB":
                    res = fn(cur_ts)
                else:
                    res = fn()
                t1 = time.perf_counter()
                elapsed_ms = (t1 - t0) * 1000.0
                if run_idx > 0:  # ignore cold run 0
                    durations.append(elapsed_ms)
            
            mean_ms = sum(durations) / len(durations)
            # Sample standard deviation (ddof=1)
            variance = sum((x - mean_ms) ** 2 for x in durations) / (len(durations) - 1)
            std_ms = math.sqrt(variance)
            print(f"mean: {mean_ms:.2f} ms ± {std_ms:.2f} ms")
            results.append((scale_name, db_name, op_name, round(mean_ms, 2), round(std_ms, 2)))
            
    cur_pg.close()
    cur_ts.close()
    conn_pg.close()
    conn_ts.close()
    influx_client.close()
    return results

if __name__ == "__main__":
    scale = sys.argv[1] if len(sys.argv) > 1 else "1m"
    res = run_benchmark_for_scale(scale)
    with open("summary_queries_clean.csv", "a") as f:
        for r in res:
            f.write(f"{r[0]},{r[1]},{r[2]},{r[3]},{r[4]}\n")
