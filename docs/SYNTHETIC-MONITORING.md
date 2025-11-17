# Synthetic Monitoring Implementation

Proactive monitoring using Blackbox Exporter and CloudWatch Synthetics for endpoint health checks.

---

## Overview

Synthetic monitoring provides:
- **Proactive detection**: Find issues before users do
- **Geographic monitoring**: Test from multiple regions
- **SLA validation**: Verify external service dependencies
- **User journey testing**: Simulate complete workflows

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│              Synthetic Monitoring Stack                 │
│                                                         │
│  Blackbox Exporter ──> HTTP/HTTPS probes               │
│         │              TCP/ICMP/DNS checks             │
│         │              SSL certificate monitoring       │
│         │                                               │
│         ▼                                               │
│  Prometheus ──> Scrape probe results                   │
│         │       Store metrics                          │
│         │                                               │
│         ▼                                               │
│  Alerting ──> Notify on probe failures                 │
│                                                         │
│  CloudWatch Synthetics (optional)                      │
│         ├──> Browser-based tests                       │
│         ├──> Multi-region testing                      │
│         └──> API journey tests                         │
└─────────────────────────────────────────────────────────┘
```

---

## Blackbox Exporter Setup

### Docker Compose Integration

Add to `docker-compose.prod.yml`:

```yaml
services:
  blackbox-exporter:
    image: prom/blackbox-exporter:latest
    container_name: blackbox-exporter
    volumes:
      - ./blackbox:/config
    command:
      - '--config.file=/config/blackbox.yml'
    ports:
      - "9115:9115"
    restart: unless-stopped
    networks:
      - monitoring

networks:
  monitoring:
    driver: bridge
```

### Blackbox Exporter Configuration

Create `blackbox/blackbox.yml`:

```yaml
modules:
  # HTTP 2xx probe
  http_2xx:
    prober: http
    timeout: 5s
    http:
      valid_http_versions: ["HTTP/1.1", "HTTP/2.0"]
      valid_status_codes: []  # Defaults to 2xx
      method: GET
      preferred_ip_protocol: "ip4"
      follow_redirects: true
      fail_if_ssl: false
      fail_if_not_ssl: false

  # HTTPS with certificate validation
  https_2xx:
    prober: http
    timeout: 5s
    http:
      valid_http_versions: ["HTTP/1.1", "HTTP/2.0"]
      method: GET
      preferred_ip_protocol: "ip4"
      follow_redirects: true
      fail_if_ssl: false
      fail_if_not_ssl: true
      tls_config:
        insecure_skip_verify: false

  # HTTP POST probe
  http_post_2xx:
    prober: http
    timeout: 5s
    http:
      method: POST
      headers:
        Content-Type: application/json
      body: '{"health": "check"}'

  # TCP probe
  tcp_connect:
    prober: tcp
    timeout: 5s
    tcp:
      preferred_ip_protocol: "ip4"

  # ICMP ping
  icmp:
    prober: icmp
    timeout: 5s
    icmp:
      preferred_ip_protocol: "ip4"

  # DNS probe
  dns_query:
    prober: dns
    timeout: 5s
    dns:
      query_name: "example.com"
      query_type: "A"

  # SSL certificate expiry check
  ssl_expiry:
    prober: http
    timeout: 5s
    http:
      method: GET
      fail_if_not_ssl: true
      tls_config:
        insecure_skip_verify: false
```

---

## Prometheus Integration

### Scrape Configuration

Add to `prometheus/prometheus.production.yml`:

```yaml
scrape_configs:
  # Blackbox exporter - HTTP probes
  - job_name: 'blackbox-http'
    metrics_path: /probe
    params:
      module: [http_2xx]
    static_configs:
      - targets:
          - https://grafana.yourdomain.com
          - https://api.yourdomain.com/health
          - https://www.yourdomain.com
          - https://yourapp.yourdomain.com/api/status
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox-exporter:9115

  # Blackbox exporter - HTTPS with cert validation
  - job_name: 'blackbox-https'
    metrics_path: /probe
    params:
      module: [https_2xx]
    static_configs:
      - targets:
          - https://grafana.yourdomain.com
          - https://api.yourdomain.com
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox-exporter:9115

  # SSL certificate expiry monitoring
  - job_name: 'blackbox-ssl-expiry'
    metrics_path: /probe
    params:
      module: [ssl_expiry]
    static_configs:
      - targets:
          - https://grafana.yourdomain.com
          - https://api.yourdomain.com
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox-exporter:9115

  # TCP connectivity checks
  - job_name: 'blackbox-tcp'
    metrics_path: /probe
    params:
      module: [tcp_connect]
    static_configs:
      - targets:
          - database.yourdomain.com:5432
          - redis.yourdomain.com:6379
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox-exporter:9115

  # ICMP ping checks
  - job_name: 'blackbox-icmp'
    metrics_path: /probe
    params:
      module: [icmp]
    static_configs:
      - targets:
          - 8.8.8.8  # Google DNS
          - 1.1.1.1  # Cloudflare DNS
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: blackbox-exporter:9115
    # Requires NET_ADMIN capability
```

---

## Alerts for Synthetic Monitoring

Add to `prometheus/alerts.yml`:

```yaml
groups:
  - name: synthetic_monitoring
    rules:
      # Endpoint down alert
      - alert: EndpointDown
        expr: probe_success == 0
        for: 5m
        labels:
          severity: critical
          type: synthetic
        annotations:
          summary: "Endpoint {{ $labels.instance }} is down"
          description: "HTTP probe failed for {{ $labels.instance }} (job: {{ $labels.job }})"
          runbook: https://runbooks.company.com/endpoint-down

      # Slow response time
      - alert: EndpointSlowResponse
        expr: probe_http_duration_seconds > 2
        for: 10m
        labels:
          severity: warning
          type: synthetic
        annotations:
          summary: "Endpoint {{ $labels.instance }} slow response"
          description: "Response time is {{ $value }}s (threshold: 2s)"

      # SSL certificate expiring soon
      - alert: SSLCertificateExpiringSoon
        expr: (probe_ssl_earliest_cert_expiry - time()) / 86400 < 30
        for: 1h
        labels:
          severity: warning
          type: ssl
        annotations:
          summary: "SSL certificate expiring soon for {{ $labels.instance }}"
          description: "Certificate expires in {{ $value }} days"

      # SSL certificate expired
      - alert: SSLCertificateExpired
        expr: (probe_ssl_earliest_cert_expiry - time()) / 86400 < 0
        for: 5m
        labels:
          severity: critical
          type: ssl
        annotations:
          summary: "SSL certificate EXPIRED for {{ $labels.instance }}"
          description: "Certificate expired {{ $value }} days ago"

      # HTTP status code error
      - alert: UnexpectedHTTPStatus
        expr: probe_http_status_code != 200
        for: 5m
        labels:
          severity: warning
          type: synthetic
        annotations:
          summary: "Unexpected HTTP status for {{ $labels.instance }}"
          description: "Got HTTP {{ $value }}, expected 200"

      # DNS resolution failure
      - alert: DNSResolutionFailure
        expr: probe_dns_lookup_time_seconds == 0
        for: 5m
        labels:
          severity: critical
          type: dns
        annotations:
          summary: "DNS resolution failed for {{ $labels.instance }}"
          description: "Unable to resolve DNS for {{ $labels.instance }}"
```

---

## Grafana Synthetic Monitoring Dashboard

Create `grafana/provisioning/dashboards/synthetic-monitoring.json`:

Key panels:
1. **Endpoint Availability Matrix** - Heatmap of all probes
2. **Response Time Graph** - Time series of probe durations
3. **SSL Certificate Expiry** - Days until expiration
4. **Success Rate Gauge** - Overall uptime percentage
5. **Probe Failure List** - Table of currently failing probes

Example queries:

```promql
# Endpoint availability (%)
avg(probe_success) by (instance) * 100

# P95 response time
histogram_quantile(0.95, sum(rate(probe_http_duration_seconds_bucket[5m])) by (le, instance))

# SSL certificate expiry (days)
(probe_ssl_earliest_cert_expiry - time()) / 86400

# Probe success over time
probe_success{job="blackbox-http"}

# Failed probes count
count(probe_success == 0) by (job)
```

---

## AWS CloudWatch Synthetics (Advanced)

For browser-based and multi-region monitoring:

### Terraform Configuration

```hcl
resource "aws_synthetics_canary" "api_health" {
  name                 = "api-health-check"
  artifact_s3_location = "s3://${aws_s3_bucket.canary_artifacts.bucket}/canary/api-health"
  execution_role_arn   = aws_iam_role.canary.arn
  handler              = "apiCanaryBlueprint.handler"
  zip_file             = "canary.zip"
  runtime_version      = "syn-nodejs-puppeteer-6.0"

  schedule {
    expression = "rate(5 minutes)"
  }

  run_config {
    timeout_in_seconds = 60
    memory_in_mb       = 1024
  }

  success_retention_period = 31
  failure_retention_period = 31

  tags = {
    Name = "API Health Check"
  }
}

# Canary script (Node.js)
resource "local_file" "canary_script" {
  filename = "canary/nodejs/node_modules/apiCanaryBlueprint.js"
  content  = <<-EOT
    const synthetics = require('Synthetics');
    const log = require('SyntheticsLogger');
    
    const apiCanaryBlueprint = async function () {
      const requestOptions = {
        hostname: 'api.yourdomain.com',
        method: 'GET',
        path: '/health',
        port: '443',
        protocol: 'https:'
      };
      
      await synthetics.executeHttpStep('Verify API health', requestOptions);
    };
    
    exports.handler = async () => {
      return await apiCanaryBlueprint();
    };
  EOT
}
```

### CloudWatch Synthetics Features

1. **Browser Testing**: Full Chrome browser for UI tests
2. **Multi-Region**: Deploy canaries in multiple AWS regions
3. **Screenshots**: Capture failures automatically
4. **HAR Files**: Network traffic recording
5. **CloudWatch Integration**: Native metrics and logs

---

## Multi-Region Monitoring

Deploy Blackbox exporter in multiple regions:

```yaml
# us-east-1
blackbox_targets:
  - url: https://api.yourdomain.com
    region: us-east-1

# eu-west-1
blackbox_targets:
  - url: https://api.yourdomain.com
    region: eu-west-1

# ap-southeast-1
blackbox_targets:
  - url: https://api.yourdomain.com
    region: ap-southeast-1
```

Alert on multi-region failures:

```promql
# Alert if down in 2+ regions
count(probe_success{job="blackbox-http"} == 0) by (instance) >= 2
```

---

## User Journey Testing

Example: Login flow test

```yaml
# blackbox.yml
modules:
  user_login_journey:
    prober: http
    timeout: 10s
    http:
      method: POST
      headers:
        Content-Type: application/json
      body: '{"username":"testuser","password":"testpass"}'
      valid_status_codes: [200, 201]
      fail_if_body_not_matches_regexp:
        - "token"
```

---

## Performance Testing

Combine with load testing:

```yaml
# Check performance under load
- alert: HighLatencyUnderLoad
  expr: |
    probe_http_duration_seconds > 1
    and
    rate(http_requests_total[1m]) > 1000
  for: 5m
  labels:
    severity: warning
  annotations:
    summary: "High latency under load for {{ $labels.instance }}"
```

---

## Best Practices

1. **Probe Frequency**: 
   - Critical endpoints: Every 1 minute
   - Standard endpoints: Every 5 minutes
   - SSL checks: Every 1 hour

2. **Timeout Settings**:
   - API endpoints: 5 seconds
   - Web pages: 10 seconds
   - Complex journeys: 30 seconds

3. **Alerting**:
   - Alert after 2-3 consecutive failures (reduce noise)
   - Different severity for different endpoints
   - Include runbook links in alerts

4. **Probe Diversity**:
   - Test from multiple locations
   - Use different probe types (HTTP, TCP, ICMP)
   - Monitor both infrastructure and application layer

---

## Deployment Commands

```bash
# Start Blackbox exporter
docker-compose -f docker-compose.prod.yml up -d blackbox-exporter

# Test probe manually
curl 'http://localhost:9115/probe?target=https://grafana.yourdomain.com&module=http_2xx'

# Validate configuration
docker run --rm -v $(pwd)/blackbox:/config \
  prom/blackbox-exporter:latest \
  --config.check --config.file=/config/blackbox.yml

# Reload Prometheus with new scrape configs
curl -X POST http://localhost:9090/-/reload
```

---

## Monitoring Metrics

Key metrics to track:

```promql
# Probe success rate (24h)
avg_over_time(probe_success[24h]) * 100

# Average response time
avg(probe_http_duration_seconds) by (instance)

# SSL certificate expiry
min((probe_ssl_earliest_cert_expiry - time()) / 86400)

# Probe duration percentiles
histogram_quantile(0.95, sum(rate(probe_duration_seconds_bucket[5m])) by (le))
```

---

## Cost Estimation

- **Blackbox Exporter**: Free (self-hosted)
- **CloudWatch Synthetics**: $0.0012 per canary run
  - 5-minute frequency: 8,640 runs/month = ~$10/month per canary
- **Data transfer**: Minimal (<1GB/month)

**Estimated monthly cost**: ~$10-50 depending on canary count

---

## References

- [Blackbox Exporter Documentation](https://github.com/prometheus/blackbox_exporter)
- [CloudWatch Synthetics](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch_Synthetics_Canaries.html)
- [Prometheus Probes Best Practices](https://prometheus.io/docs/guides/multi-target-exporter/)
