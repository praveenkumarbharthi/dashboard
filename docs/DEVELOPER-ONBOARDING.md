# Developer Onboarding Guide

Welcome to the ECS Observability & Management Platform team! This guide will help you get up to speed quickly.

---

## Table of Contents

1. [First Day Setup](#first-day-setup)
2. [System Architecture Overview](#system-architecture-overview)
3. [Development Environment](#development-environment)
4. [Common Tasks](#common-tasks)
5. [Troubleshooting Guide](#troubleshooting-guide)
6. [Learning Resources](#learning-resources)

---

## First Day Setup

### Prerequisites Checklist

- [ ] AWS Console access (IAM user credentials)
- [ ] SSH key pair for EC2 access
- [ ] Slack workspace access (#observability, #incidents)
- [ ] PagerDuty account (for on-call rotation)
- [ ] GitHub repository access
- [ ] Grafana admin credentials
- [ ] VPN credentials (if applicable)

### Access Verification

```bash
# 1. Test AWS CLI access
aws sts get-caller-identity

# Expected output:
# {
#   "UserId": "AIDXXXXXXXXXXXXXXXXXX",
#   "Account": "123456789012",
#   "Arn": "arn:aws:iam::123456789012:user/yourname"
# }

# 2. Configure AWS CLI
aws configure
# AWS Access Key ID: YOUR_KEY
# AWS Secret Access Key: YOUR_SECRET
# Default region: us-east-1
# Default output format: json

# 3. Test EC2 access
ssh -i ~/.ssh/observability-key.pem ec2-user@<INSTANCE_IP>

# 4. Clone repository
git clone git@github.com:yourorg/dashboard.git
cd dashboard
```

### Tools Installation

```bash
# macOS
brew install terraform kubectl docker-compose jq yq awscli

# Linux (Ubuntu/Debian)
sudo apt-get update
sudo apt-get install -y docker.io docker-compose jq

# Install Terraform
wget https://releases.hashicorp.com/terraform/1.6.0/terraform_1.6.0_linux_amd64.zip
unzip terraform_1.6.0_linux_amd64.zip
sudo mv terraform /usr/local/bin/

# Install AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install
```

---

## System Architecture Overview

### High-Level Components

```
┌─────────────────────────────────────────────────────────┐
│                    Observability Stack                  │
│                                                         │
│  Grafana ──> Dashboards, Alerting, Visualization       │
│     │                                                   │
│     ├──> Prometheus (Metrics)                          │
│     ├──> Loki (Logs)                                   │
│     └──> Jaeger (Traces)                               │
│                                                         │
│  Data Sources:                                          │
│     ├──> ECS Services (via service discovery)          │
│     ├──> CloudWatch Logs (via Promtail)                │
│     └──> Application traces (via OTLP)                 │
│                                                         │
│  Alerting:                                              │
│     └──> Alertmanager ──> Slack, PagerDuty, Email      │
└─────────────────────────────────────────────────────────┘
```

### Key Directories

| Path | Purpose |
|------|---------|
| `/prometheus` | Metrics collection config |
| `/loki` | Log aggregation config |
| `/grafana` | Dashboards and datasources |
| `/alertmanager` | Alert routing rules |
| `/terraform` | Infrastructure as Code |
| `/scripts` | Deployment and utility scripts |
| `/docs` | Documentation |
| `/runbooks` | Incident response procedures |

---

## Development Environment

### Local Development Setup

```bash
# 1. Start local stack
cd dashboard
docker-compose up -d

# 2. Verify all containers running
docker-compose ps

# Expected output:
# NAME                COMMAND                  STATUS              PORTS
# grafana             "/run.sh"                Up 2 minutes        0.0.0.0:3000->3000/tcp
# prometheus          "/bin/prometheus..."     Up 2 minutes        0.0.0.0:9090->9090/tcp
# loki                "/usr/bin/loki..."       Up 2 minutes        0.0.0.0:3100->3100/tcp
# promtail            "/usr/bin/promtail..."   Up 2 minutes        
# jaeger              "/go/bin/all-in-one..."  Up 2 minutes        Multiple ports
# alertmanager        "/bin/alertmanager..."   Up 2 minutes        0.0.0.0:9093->9093/tcp
# cadvisor            "/usr/bin/cadvisor..."   Up 2 minutes        0.0.0.0:8080->8080/tcp

# 3. Access UIs
# Grafana: http://localhost:3000 (admin/admin)
# Prometheus: http://localhost:9090
# Alertmanager: http://localhost:9093
# Jaeger: http://localhost:16686
```

### Configuration Changes

```bash
# Edit Prometheus config
vi prometheus/prometheus.yml

# Validate configuration
docker run --rm -v $(pwd)/prometheus:/etc/prometheus \
  prom/prometheus:latest promtool check config /etc/prometheus/prometheus.yml

# Reload Prometheus (no restart needed)
curl -X POST http://localhost:9090/-/reload

# Edit Grafana datasources
vi grafana/provisioning/datasources/datasources.yml

# Restart Grafana to apply changes
docker-compose restart grafana
```

### Testing Configuration Changes

```bash
# Test Prometheus scrape config
curl http://localhost:9090/api/v1/targets | jq '.data.activeTargets[] | {job:.labels.job, health:.health}'

# Test Loki log ingestion
curl -s "http://localhost:3100/loki/api/v1/query?query={job=\"varlogs\"}" | jq

# Test alert rules
docker exec prometheus promtool check rules /etc/prometheus/alerts.yml

# Trigger test alert
docker exec prometheus promtool test rules /etc/prometheus/alerts.test.yml
```

---

## Common Tasks

### Task 1: Add New Dashboard

```bash
# 1. Create dashboard JSON file
vi grafana/provisioning/dashboards/my-new-dashboard.json

# 2. Validate JSON
cat grafana/provisioning/dashboards/my-new-dashboard.json | jq .

# 3. Restart Grafana or use API
curl -X POST http://admin:admin@localhost:3000/api/admin/provisioning/dashboards/reload

# 4. Verify in UI
# Go to Grafana > Dashboards > Browse
```

### Task 2: Add New Prometheus Alert

```bash
# 1. Edit alerts file
vi prometheus/alerts.yml

# Add your alert rule:
# - alert: MyNewAlert
#   expr: up{job="my-service"} == 0
#   for: 5m
#   labels:
#     severity: warning
#   annotations:
#     summary: "My service is down"

# 2. Validate syntax
docker run --rm -v $(pwd)/prometheus:/etc/prometheus \
  prom/prometheus:latest promtool check rules /etc/prometheus/alerts.yml

# 3. Reload Prometheus
curl -X POST http://localhost:9090/-/reload

# 4. Check alert is loaded
curl http://localhost:9090/api/v1/rules | jq '.data.groups[].rules[] | select(.name=="MyNewAlert")'
```

### Task 3: Add New ECS Service to Monitoring

```bash
# 1. Ensure service exposes /metrics endpoint
# Add to your application:
# - Prometheus client library
# - HTTP endpoint at /metrics

# 2. Tag ECS service for discovery
aws ecs tag-resource \
  --resource-arn arn:aws:ecs:us-east-1:123456789012:service/my-cluster/my-service \
  --tags key=prometheus,value=scrape

# 3. Wait for Prometheus service discovery (60s)
# Check targets page: http://localhost:9090/targets

# 4. Verify metrics
# Query in Prometheus:
# up{job="ecs"}
```

### Task 4: Deploy Configuration Changes to Production

```bash
# 1. Make changes locally and test
docker-compose restart prometheus

# 2. Commit changes
git add prometheus/prometheus.yml
git commit -m "Add new scrape target for XYZ service"
git push origin main

# 3. SSH to production instance
ssh -i ~/.ssh/observability-key.pem ec2-user@<INSTANCE_IP>

# 4. Pull latest changes
cd /opt/observability
git pull origin main

# 5. Validate configuration
docker run --rm -v $(pwd)/prometheus:/etc/prometheus \
  prom/prometheus:latest promtool check config /etc/prometheus/prometheus.production.yml

# 6. Apply changes
docker-compose -f docker-compose.prod.yml restart prometheus

# 7. Verify in Grafana
# Check dashboards are still loading
# Verify new metrics appearing
```

### Task 5: Investigate Missing Metrics

```bash
# 1. Check Prometheus targets
curl http://localhost:9090/api/v1/targets | jq '.data.activeTargets[] | select(.health != "up")'

# 2. Check scrape errors
# Prometheus UI > Status > Targets > Filter by "down"

# 3. Test endpoint manually
curl http://<SERVICE_IP>:9090/metrics

# 4. Check ECS service discovery
curl http://localhost:9090/api/v1/targets?state=active | jq '.data.activeTargets[0]'

# 5. Check IAM permissions
# Verify instance profile has ecs:DescribeTasks permission

# 6. Review Prometheus logs
docker-compose logs prometheus | grep -i error
```

---

## Troubleshooting Guide

### Common Issues and Solutions

#### Issue 1: "Grafana dashboard shows 'No Data'"

**Diagnosis:**
```bash
# Check if Prometheus datasource is working
curl http://localhost:3000/api/datasources/proxy/1/api/v1/query?query=up

# Check if query returns data
curl 'http://localhost:9090/api/v1/query?query=up{job="prometheus"}'
```

**Solution:**
1. Verify Prometheus is scraping targets (check /targets page)
2. Verify time range in dashboard (use "Last 5 minutes")
3. Check datasource configuration in Grafana
4. Try simpler query first: `up`

---

#### Issue 2: "Alert not firing despite condition being met"

**Diagnosis:**
```bash
# Check alert state in Prometheus
curl http://localhost:9090/api/v1/rules | jq '.data.groups[].rules[] | select(.name=="YourAlert")'

# Check Alertmanager is receiving alerts
curl http://localhost:9093/api/v1/alerts
```

**Solution:**
1. Verify `for:` duration has elapsed
2. Check alert routing in Alertmanager config
3. Verify receiver configuration (Slack webhook, etc.)
4. Check Alertmanager logs for errors

---

#### Issue 3: "High memory usage on Prometheus"

**Diagnosis:**
```bash
# Check memory usage
docker stats prometheus --no-stream

# Check series cardinality
curl http://localhost:9090/api/v1/status/tsdb | jq '.data.seriesCountByMetricName'
```

**Solution:**
1. Reduce retention time (`--storage.tsdb.retention.time=7d`)
2. Reduce scrape frequency (change `scrape_interval`)
3. Drop unnecessary metrics using `metric_relabel_configs`
4. Increase EC2 instance size

---

#### Issue 4: "Logs not appearing in Loki"

**Diagnosis:**
```bash
# Check Promtail logs
docker-compose logs promtail --tail=100

# Query Loki directly
curl -G -s "http://localhost:3100/loki/api/v1/query" --data-urlencode 'query={job="varlogs"}'

# Check CloudWatch log groups
aws logs describe-log-groups --region us-east-1
```

**Solution:**
1. Verify CloudWatch logs exist
2. Check Promtail IAM permissions
3. Verify VPC endpoint connectivity (if using PrivateLink)
4. Check Promtail configuration for correct log group names

---

## Learning Resources

### Week 1: Fundamentals

**Day 1-2: Prometheus Basics**
- [ ] Read: [Prometheus Documentation](https://prometheus.io/docs/introduction/overview/)
- [ ] Watch: [Prometheus Introduction Video](https://www.youtube.com/watch?v=h4Sl21AKiDg)
- [ ] Exercise: Write 5 PromQL queries in local environment
- [ ] Create: Simple alert rule for high CPU usage

**Day 3-4: Grafana Dashboards**
- [ ] Read: [Grafana Getting Started](https://grafana.com/docs/grafana/latest/getting-started/)
- [ ] Watch: [Building Dashboards Tutorial](https://grafana.com/tutorials/)
- [ ] Exercise: Create dashboard with 3 panels (graph, stat, table)
- [ ] Clone: Existing dashboard and modify it

**Day 5: Loki & Promtail**
- [ ] Read: [Loki Documentation](https://grafana.com/docs/loki/latest/)
- [ ] Exercise: Query logs using LogQL
- [ ] Setup: Promtail to scrape local log files

### Week 2: Advanced Topics

**Day 6-7: Alert Rules & Alertmanager**
- [ ] Read: [Alerting Rules](https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/)
- [ ] Exercise: Create warning and critical alerts
- [ ] Configure: Slack notifications in Alertmanager
- [ ] Test: Trigger test alert

**Day 8-9: AWS Integration**
- [ ] Read: [ECS Service Discovery](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#ecs_sd_config)
- [ ] Exercise: Set up CloudWatch Logs integration
- [ ] Deploy: Sample ECS service with metrics endpoint

**Day 10: On-Call Training**
- [ ] Shadow: Senior engineer during on-call shift
- [ ] Read: [Incident Response Runbooks](../runbooks/INCIDENT-RESPONSE.md)
- [ ] Practice: Simulated incident scenario
- [ ] Review: Past incident PIRs

### Ongoing Learning

**Required Reading:**
- Architecture diagrams (docs/ARCHITECTURE.md)
- Migration guide (MIGRATION-GUIDE.md)
- Security best practices (docs/SECRETS-MANAGER-INTEGRATION.md)
- Disaster recovery plan (docs/DISASTER-RECOVERY.md)

**Recommended Certifications:**
- AWS Certified Solutions Architect - Associate
- Prometheus Certified Associate (PCA)
- Certified Kubernetes Administrator (CKA)

**Internal Resources:**
- Weekly knowledge sharing sessions (Fridays 2pm)
- Observability Slack channel: #observability
- Team wiki: confluence.company.com/observability

---

## Getting Help

### Support Channels

| Issue Type | Channel | Response Time |
|------------|---------|---------------|
| Questions | #observability Slack | < 1 hour |
| Urgent production issue | @oncall in #incidents | < 15 minutes |
| Feature requests | GitHub issues | 2-3 days |
| Access issues | #it-support | < 4 hours |

### Key Contacts

- **Team Lead:** @teamlead (Slack)
- **Senior Engineer:** @senior (Slack)
- **Architecture Questions:** @architect (Slack)
- **On-Call (24/7):** Page via PagerDuty

---

## Next Steps

After completing this guide:

1. [ ] Schedule 1:1 with team lead
2. [ ] Join #observability and #incidents Slack channels
3. [ ] Complete Week 1 learning objectives
4. [ ] Deploy first configuration change to dev environment
5. [ ] Shadow on-call engineer for one shift
6. [ ] Present learnings at Friday team meeting

Welcome to the team! 🎉
