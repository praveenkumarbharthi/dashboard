# SLI/SLO Monitoring Framework

Service Level Indicators (SLIs) and Service Level Objectives (SLOs) implementation for enterprise-grade reliability.

---

## Overview

This framework provides:
- Standardized SLI definitions
- SLO targets and error budgets
- Automated monitoring dashboards
- Alerting based on error budget burn rate

---

## Service Level Definitions

### SLI Categories

1. **Availability**: Is the service up and responding?
2. **Latency**: How fast is the service responding?
3. **Correctness**: Are requests returning correct results?
4. **Throughput**: How many requests can the service handle?

---

## Prometheus Recording Rules for SLIs

Create `/prometheus/sli-recording-rules.yml`:

```yaml
groups:
  - name: sli_availability
    interval: 30s
    rules:
      # Availability SLI - Percentage of successful requests
      - record: sli:availability:ratio_rate5m
        expr: |
          sum(rate(http_requests_total{status=~"2.."}[5m])) by (service)
          /
          sum(rate(http_requests_total[5m])) by (service)

      # Long-term availability (30d rolling)
      - record: sli:availability:ratio_rate30d
        expr: |
          sum(rate(http_requests_total{status=~"2.."}[30d])) by (service)
          /
          sum(rate(http_requests_total[30d])) by (service)

  - name: sli_latency
    interval: 30s
    rules:
      # P95 latency SLI
      - record: sli:latency:p95_5m
        expr: |
          histogram_quantile(0.95,
            sum(rate(http_request_duration_seconds_bucket[5m])) by (le, service)
          )

      # P99 latency SLI
      - record: sli:latency:p99_5m
        expr: |
          histogram_quantile(0.99,
            sum(rate(http_request_duration_seconds_bucket[5m])) by (le, service)
          )

  - name: sli_correctness
    interval: 30s
    rules:
      # Correctness - Percentage of non-5xx responses
      - record: sli:correctness:ratio_rate5m
        expr: |
          sum(rate(http_requests_total{status!~"5.."}[5m])) by (service)
          /
          sum(rate(http_requests_total[5m])) by (service)

  - name: sli_throughput
    interval: 30s
    rules:
      # Requests per second
      - record: sli:throughput:requests_per_second
        expr: |
          sum(rate(http_requests_total[5m])) by (service)

  - name: slo_compliance
    interval: 1m
    rules:
      # SLO: 99.9% availability (monthly)
      - record: slo:availability:target
        expr: 0.999

      - record: slo:availability:remaining_budget
        expr: |
          slo:availability:target - sli:availability:ratio_rate30d

      # SLO: 95% of requests < 500ms
      - record: slo:latency:target
        expr: 0.500

      - record: slo:latency:compliance
        expr: |
          (sli:latency:p95_5m < bool 0.500) == 1
```

---

## SLO Targets

### Critical Services

| Service | SLI | Target | Measurement Window |
|---------|-----|--------|-------------------|
| API Gateway | Availability | 99.95% | 30 days |
| API Gateway | Latency (P95) | < 200ms | 7 days |
| Auth Service | Availability | 99.99% | 30 days |
| Auth Service | Latency (P99) | < 100ms | 7 days |
| Payment Service | Availability | 99.99% | 30 days |
| Payment Service | Correctness | 99.99% | 30 days |

### Standard Services

| Service | SLI | Target | Measurement Window |
|---------|-----|--------|-------------------|
| Web Frontend | Availability | 99.9% | 30 days |
| Web Frontend | Latency (P95) | < 1s | 7 days |
| Background Jobs | Completion Rate | 99% | 7 days |
| Data Pipeline | Throughput | > 10K/s | 1 day |

---

## Error Budget Calculation

Error budget = (1 - SLO) × Total requests

**Example:**
- SLO: 99.9% availability
- Monthly requests: 100M
- Error budget: (1 - 0.999) × 100M = 100K failed requests/month
- Daily budget: 100K / 30 = ~3,333 failed requests/day
- Hourly budget: 3,333 / 24 = ~139 failed requests/hour

---

## Error Budget Burn Rate Alerts

Add to `/prometheus/alerts.yml`:

```yaml
groups:
  - name: slo_alerts
    rules:
      # Fast burn rate: 2% budget in 1 hour (critical)
      - alert: ErrorBudgetBurnRateCritical
        expr: |
          (
            sum(rate(http_requests_total{status=~"5.."}[1h])) by (service)
            /
            sum(rate(http_requests_total[1h])) by (service)
          ) > 0.02
        for: 5m
        labels:
          severity: critical
          slo: availability
        annotations:
          summary: "Critical error budget burn rate for {{ $labels.service }}"
          description: "{{ $labels.service }} is burning 2% of monthly error budget per hour (current rate: {{ $value | humanizePercentage }})"
          runbook: https://runbooks.company.com/error-budget-critical

      # Medium burn rate: 5% budget in 6 hours (warning)
      - alert: ErrorBudgetBurnRateHigh
        expr: |
          (
            sum(rate(http_requests_total{status=~"5.."}[6h])) by (service)
            /
            sum(rate(http_requests_total[6h])) by (service)
          ) > 0.05
        for: 30m
        labels:
          severity: warning
          slo: availability
        annotations:
          summary: "High error budget burn rate for {{ $labels.service }}"
          description: "{{ $labels.service }} burning 5% of monthly budget per 6 hours (current rate: {{ $value | humanizePercentage }})"

      # Latency SLO violation
      - alert: LatencySLOViolation
        expr: |
          sli:latency:p95_5m > 0.500
        for: 15m
        labels:
          severity: warning
          slo: latency
        annotations:
          summary: "P95 latency exceeds SLO target for {{ $labels.service }}"
          description: "P95 latency is {{ $value }}s, exceeding 500ms target"

      # Error budget exhausted
      - alert: ErrorBudgetExhausted
        expr: |
          slo:availability:remaining_budget < 0
        for: 5m
        labels:
          severity: critical
          slo: availability
        annotations:
          summary: "Error budget exhausted for {{ $labels.service }}"
          description: "Monthly error budget completely consumed. Current availability: {{ $value | humanizePercentage }}"
          action: "Implement feature freeze until availability improves"
```

---

## Grafana SLO Dashboard

Create `/grafana/provisioning/dashboards/slo-dashboard.json`:

```json
{
  "dashboard": {
    "title": "SLO Dashboard",
    "tags": ["slo", "sli", "reliability"],
    "timezone": "browser",
    "panels": [
      {
        "title": "30-Day Availability SLI",
        "type": "graph",
        "targets": [
          {
            "expr": "sli:availability:ratio_rate30d * 100",
            "legendFormat": "{{ service }} availability"
          },
          {
            "expr": "slo:availability:target * 100",
            "legendFormat": "SLO Target (99.9%)"
          }
        ],
        "yaxes": [
          {
            "format": "percent",
            "min": 99,
            "max": 100
          }
        ]
      },
      {
        "title": "Error Budget Remaining",
        "type": "gauge",
        "targets": [
          {
            "expr": "slo:availability:remaining_budget * 100",
            "legendFormat": "{{ service }}"
          }
        ],
        "options": {
          "thresholds": {
            "mode": "absolute",
            "steps": [
              {"value": 0, "color": "red"},
              {"value": 0.001, "color": "orange"},
              {"value": 0.005, "color": "yellow"},
              {"value": 0.01, "color": "green"}
            ]
          }
        }
      },
      {
        "title": "P95 Latency vs SLO",
        "type": "graph",
        "targets": [
          {
            "expr": "sli:latency:p95_5m",
            "legendFormat": "{{ service }} P95"
          },
          {
            "expr": "slo:latency:target",
            "legendFormat": "SLO Target (500ms)"
          }
        ]
      },
      {
        "title": "Error Budget Burn Rate (1h)",
        "type": "graph",
        "targets": [
          {
            "expr": "sum(rate(http_requests_total{status=~\"5..\"}[1h])) by (service) / sum(rate(http_requests_total[1h])) by (service) * 100",
            "legendFormat": "{{ service }} error rate"
          }
        ],
        "alert": {
          "name": "Error Budget Burn Alert",
          "conditions": [
            {
              "evaluator": {"params": [2], "type": "gt"},
              "query": {"params": ["A", "1h", "now"]},
              "type": "query"
            }
          ]
        }
      },
      {
        "title": "Requests by Status Code",
        "type": "timeseries",
        "targets": [
          {
            "expr": "sum(rate(http_requests_total[5m])) by (status)",
            "legendFormat": "HTTP {{ status }}"
          }
        ]
      }
    ]
  }
}
```

---

## Error Budget Policy

### When Error Budget is Healthy (> 10% remaining)

- ✅ Feature releases allowed
- ✅ Experimental features enabled
- ✅ Performance optimization lower priority
- ✅ Normal deployment cadence

### When Error Budget is Low (1-10% remaining)

- ⚠️ Feature freeze for non-critical changes
- ⚠️ Focus on reliability improvements
- ⚠️ Increase monitoring and alerting
- ⚠️ Deployment approval required

### When Error Budget is Exhausted (< 1% remaining)

- 🚨 Complete feature freeze
- 🚨 All hands on reliability
- 🚨 Root cause analysis mandatory
- 🚨 Executive escalation
- 🚨 No deployments except critical fixes

---

## SLO Review Cadence

### Weekly Review
- Review current SLO compliance
- Check error budget consumption rate
- Identify services at risk
- Quick wins for improvement

### Monthly Review
- Full SLO compliance report
- Error budget post-mortem
- Update SLO targets if needed
- Capacity planning based on trends

### Quarterly Review
- Strategic SLO reassessment
- Investment in reliability vs features
- Update SLI definitions
- Benchmark against industry standards

---

## Implementation Checklist

- [ ] Add SLI recording rules to Prometheus
- [ ] Deploy SLO dashboard to Grafana
- [ ] Configure error budget alerts
- [ ] Instrument applications with SLI metrics
- [ ] Document SLO targets per service
- [ ] Train team on error budget policy
- [ ] Set up weekly SLO review meeting
- [ ] Create runbook for SLO violations
- [ ] Integrate SLOs into deployment pipeline
- [ ] Add SLO compliance to team OKRs

---

## Example Queries

### Check Current Availability SLI
```promql
# 7-day availability
sum(rate(http_requests_total{status=~"2.."}[7d])) by (service)
/
sum(rate(http_requests_total[7d])) by (service)
```

### Calculate Error Budget Consumption
```promql
# Errors in last 30 days
sum(increase(http_requests_total{status=~"5.."}[30d])) by (service)
```

### Latency Distribution
```promql
# Histogram of latencies
histogram_quantile(0.50, sum(rate(http_request_duration_seconds_bucket[5m])) by (le, service))  # P50
histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le, service))  # P95
histogram_quantile(0.99, sum(rate(http_request_duration_seconds_bucket[5m])) by (le, service))  # P99
```

---

## References

- [Google SRE Book - SLOs](https://sre.google/sre-book/service-level-objectives/)
- [Prometheus Recording Rules](https://prometheus.io/docs/prometheus/latest/configuration/recording_rules/)
- [Error Budget Policy Template](https://sre.google/workbook/error-budget-policy/)
- [SLO Implementation Guide](https://cloud.google.com/blog/products/devops-sre/sre-fundamentals-slis-slas-and-slos)
