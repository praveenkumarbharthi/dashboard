## Objectives
- Start the local observability stack and confirm all core services are healthy.
- Exercise the sample app to generate metrics, logs, and traces.
- Verify Grafana dashboards, Prometheus readiness, Jaeger UI, and Alertmanager.
- Run automated tests to validate the sample app behavior.

## Prerequisites
- Docker Desktop running and `docker compose` available.
- Ports free: `3002`, `9091`, `16687`, `5001`, `3101`, `8081`, `9093`.
- macOS environment (current workspace).

## Start Stack
- Preferred: `./scripts/run-stack.sh` (see `scripts/run-stack.sh:18-57`).
- Manual: `docker compose up -d` (see `README.md:178-194`).
- Services started per `docker-compose.yml:3-138`.

## Health Checks
- Grafana: `curl http://localhost:3002/api/health` → expect `{ "database": "ok" ... }` (`scripts/run-stack.sh:38-41`).
- Prometheus: `curl http://localhost:9091/-/ready` → `HTTP 200` (`docker-compose.yml:17-33`).
- Jaeger UI: open `http://localhost:16687` (`docker-compose.yml:77-86`).
- Alertmanager: open `http://localhost:9093` (`docker-compose.yml:125-133`).

## Sample App Checks
- Port mapping: `5001:5000` (`docker-compose.yml:7-12`), server default port `5000` (`sample-app/app.py:106-114`).
- Home: `curl -i http://localhost:5001/` → `HTTP/1.1 200`, `Content-Type: text/plain`, body `Sample App Home` (`sample-app/app.py:51-59`).
- Data: `curl -i http://localhost:5001/api/data` → `HTTP/1.1 200`, `Content-Type: application/json`, keys `status,data,timestamp` (`sample-app/app.py:60-94`).
- Generate telemetry: `for i in {1..20}; do curl -s http://localhost:5001/api/data >/dev/null; sleep 1; done` (`README.md:192-194`).

## Grafana & Dashboards
- Open Grafana: `http://localhost:3002` (admin/admin) (`README.md:184`).
- Preprovisioned datasources/dashboards: `grafana/provisioning/...` (`docker-compose.yml:96-103`).
- Local Docker dashboard: `http://localhost:3002/d/local-docker/local-docker-cadvisor` (`README.md:151-155`).
- Expect cAdvisor graphs, Prometheus, Loki, Jaeger datasources connected.

## Tracing & Logs
- Tracer endpoint OTLP gRPC `jaeger:4317` (`sample-app/app.py:21-41`, `docker-compose.yml:77-86`).
- In Jaeger UI, select service `sample-service` and see spans `home`, `get_data`, `not_found` (`sample-app/app.py:52,61,97`).
- Logs via Promtail → Loki: view in Grafana Explore; filter by container `sample-app`.

## Tests
- Quick local: `pytest -q sample-app tests` (uses `pytest.ini`, `conftest.py`).
- In containers: `docker compose -f docker-compose.test.yml up --build` (`docker-compose.test.yml:4-16`, `sample-app/Dockerfile.test:1-12`).
- Expected tests: basic sanity (`tests/test_basic.py:3-20`), HTTP handlers and tracer (`sample-app/test_app.py:22-229`).

## Expected Results
- All health endpoints return `200` or render UI.
- Grafana shows the Local Docker dashboard with data.
- Jaeger lists `sample-service` with spans from your requests.
- `pytest` exits with status `0` and no failures.

## Troubleshooting
- Ports busy: stop conflicting apps or change mappings (see `README.md:515-520`).
- Docker not running: start Docker Desktop.
- Slow pulls: rerun `docker compose up -d` after images finish downloading.
- Jaeger service not found: ensure telemetry generated via the `for` loop.

## Next Step
- With your confirmation, I will:
  - Run the stack, perform the health checks, generate telemetry, and capture outputs.
  - Run the test suite locally and via the test compose file.
  - Provide a concise report with endpoints reachable, dashboard screenshots/links, and test results.