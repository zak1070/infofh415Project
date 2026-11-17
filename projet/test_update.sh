#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "Testing updates..."

docker exec -i tsdb_postgres psql -U postgres -d devops -c "UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';"
docker exec -i tsdb_timescale psql -U postgres -d devops -c "UPDATE cpu SET usage_user = 99 WHERE host = 'host_0' AND time = '2026-01-01 00:00:00+00';"
echo "cpu,hostname=host_0,region=eu-central-1 usage_user=99i 1767225600000000000" | docker exec -i tsdb_influx influx write --bucket devops --org ulb --token super-secret-admin-token --format lp

echo "Updates done."
