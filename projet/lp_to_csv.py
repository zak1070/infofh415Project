#!/usr/bin/env python3
"""
Convert Influx Line Protocol (devops cpu metric) to TSV for PostgreSQL / TimescaleDB COPY.
Columns output: time \t host \t region \t usage_user \t usage_system \t usage_idle
"""
import sys
from datetime import datetime, timezone

def main():
    write = sys.stdout.write
    for line in sys.stdin:
        if not line.startswith("cpu,"):
            continue
        try:
            p1, p2, p3 = line.strip().split(" ")
            tags = dict(kv.split("=", 1) for kv in p1.split(",")[1:])
            fields = dict(kv.split("=", 1) for kv in p2.split(","))
            ts_ns = int(p3)
            ts = datetime.fromtimestamp(ts_ns / 1e9, tz=timezone.utc).strftime("%Y-%m-%d %H:%M:%S+00")
            host = tags.get("hostname", "")
            region = tags.get("region", "")
            u_user = fields.get("usage_user", "0").rstrip("i")
            u_sys = fields.get("usage_system", "0").rstrip("i")
            u_idle = fields.get("usage_idle", "0").rstrip("i")
            write(f"{ts}\t{host}\t{region}\t{u_user}\t{u_sys}\t{u_idle}\n")
        except Exception:
            continue

if __name__ == "__main__":
    main()
