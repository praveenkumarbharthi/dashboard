#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${SCRIPT_DIR}/.."
cd "${REPO_DIR}"

COMPOSE_CMD="docker compose"
if ! docker compose version >/dev/null 2>&1; then
  if command -v docker-compose >/dev/null 2>&1; then
    COMPOSE_CMD="docker-compose"
  else
    echo "Error: docker compose or docker-compose is required" >&2
    exit 1
  fi
fi

echo "Starting monitoring stack..."
${COMPOSE_CMD} up -d

wait_for() {
  local name="$1"; shift
  local url="$1"; shift
  local timeout="${1:-60}"
  echo -n "Waiting for ${name} at ${url} ... "
  local start=$(date +%s)
  until curl -fsS "$url" >/dev/null 2>&1; do
    sleep 2
    local now=$(date +%s)
    if [ $((now - start)) -ge "$timeout" ]; then
      echo "timeout"
      return 1
    fi
  done
  echo "ready"
}

# Health/ready endpoints
wait_for "Grafana"    "http://localhost:3002/api/health" 90 || true
wait_for "Prometheus" "http://localhost:9091/-/ready"   90 || true
wait_for "Jaeger"     "http://localhost:16687"          60 || true

cat <<EOF

Stack is up. Open the dashboards:
- Grafana:     http://localhost:3002  (admin/admin)
- Prometheus:  http://localhost:9091
- Jaeger:      http://localhost:16687
- Sample App:  http://localhost:5001

Tip: Generate traffic: for i in {1..20}; do curl -s http://localhost:5001/api/data >/dev/null; sleep 1; done
EOF

# On macOS, auto-open Grafana if possible
if command -v open >/dev/null 2>&1; then
  open "http://localhost:3002"
fi


