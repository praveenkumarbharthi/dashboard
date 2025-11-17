# Incident Response Runbooks

Operational procedures for handling incidents in production environment.

---

## Table of Contents

1. [High Severity Incidents](#high-severity-incidents)
2. [Service-Specific Runbooks](#service-specific-runbooks)
3. [Escalation Procedures](#escalation-procedures)
4. [Post-Incident Reviews](#post-incident-reviews)

---

## Incident Severity Levels

| Severity | Impact | Response Time | Examples |
|----------|--------|---------------|----------|
| **P0 - Critical** | Complete service outage | 15 minutes | Grafana down, all metrics unavailable |
| **P1 - High** | Major functionality impaired | 1 hour | Prometheus scraping failing, no new metrics |
| **P2 - Medium** | Partial functionality impaired | 4 hours | Single dashboard broken, slow queries |
| **P3 - Low** | Minor issues, workaround available | 1 business day | Cosmetic issues, non-critical alerts |

---

## High Severity Incidents

### P0: Complete Observability Platform Outage

**Symptoms:**
- Grafana UI unreachable (502/503/504 errors)
- No metrics being collected
- All dashboards showing "No data"
- Alerts not firing

**Immediate Actions (0-15 minutes):**

1. **Declare Incident**
   ```bash
   # Post in #incidents Slack channel
   "@here P0 INCIDENT: Observability platform down"
   
   # Start incident bridge
   # Create PagerDuty incident
   ```

2. **Check Infrastructure Health**
   ```bash
   # SSH to observability EC2 instance
   ssh -i ~/.ssh/observability-key.pem ec2-user@<INSTANCE_IP>
   
   # Check Docker containers
   docker ps
   docker-compose -f /opt/observability/docker-compose.prod.yml ps
   
   # Check system resources
   top
   df -h
   free -m
   ```

3. **Check AWS Console**
   - EC2 instance status (stopped, terminated, degraded?)
   - ECS service health
   - CloudWatch alarms
   - VPC connectivity (route tables, security groups)

**Recovery Steps:**

**Scenario A: EC2 Instance Down**
```bash
# From AWS console or CLI
aws ec2 start-instances --instance-ids i-xxxxxx --region us-east-1

# Wait for instance to come up (2-3 minutes)
aws ec2 describe-instances --instance-ids i-xxxxxx \
  --query 'Reservations[0].Instances[0].State.Name' \
  --region us-east-1

# SSH in and start services
ssh ec2-user@<INSTANCE_IP>
cd /opt/observability
docker-compose -f docker-compose.prod.yml up -d

# Verify all containers started
docker ps | grep -E "grafana|prometheus|loki|jaeger|alertmanager"
```

**Scenario B: Docker Containers Crashed**
```bash
# Check container logs
docker-compose -f /opt/observability/docker-compose.prod.yml logs --tail=100 grafana
docker-compose -f /opt/observability/docker-compose.prod.yml logs --tail=100 prometheus
docker-compose -f /opt/observability/docker-compose.prod.yml logs --tail=100 loki

# Common issues and fixes:
# 1. Out of disk space
df -h
# If needed: Clean up old docker images/volumes
docker system prune -a --volumes

# 2. Corrupted data
# Backup and remove corrupted data
mv /opt/observability/data/grafana /opt/observability/data/grafana.backup
mv /opt/observability/data/prometheus /opt/observability/data/prometheus.backup

# Restart containers
docker-compose -f /opt/observability/docker-compose.prod.yml restart

# 3. Configuration error
# Validate configs
docker run --rm -v /opt/observability/prometheus:/etc/prometheus \
  prom/prometheus:latest promtool check config /etc/prometheus/prometheus.yml

# Fix and reload
docker-compose -f /opt/observability/docker-compose.prod.yml restart prometheus
```

**Scenario C: Network/ALB Issues**
```bash
# Check ALB health
aws elbv2 describe-target-health \
  --target-group-arn <TARGET_GROUP_ARN> \
  --region us-east-1

# Check security group rules
aws ec2 describe-security-groups \
  --group-ids <SG_ID> \
  --region us-east-1

# Test connectivity from ALB to EC2
# From observability instance:
curl http://localhost:3000/api/health

# Check if service is listening
netstat -tlnp | grep :3000
```

**Validation (15-30 minutes):**
```bash
# 1. Check Grafana UI
curl -k https://observability.yourdomain.com/api/health

# 2. Verify metrics collection
# Open Grafana, go to Explore, run query:
up{job="prometheus"}

# 3. Verify logs ingestion
# In Grafana Explore (Loki datasource):
{job="varlogs"}

# 4. Check alerting
# Prometheus UI: http://INSTANCE_IP:9090/alerts
# Should see alerts in "firing" or "pending" state

# 5. Verify all dashboards loading
# Click through each dashboard in Grafana
```

**Communication:**
```
[15 min] INVESTIGATING: Observability platform unreachable. 
         Checking EC2/Docker status.

[30 min] IDENTIFIED: Docker containers crashed due to disk full.
         Cleaning up and restarting services.

[45 min] MONITORING: All services restarted. Metrics flowing.
         Validating dashboards.

[60 min] RESOLVED: Full functionality restored. 
         Monitoring for stability. PIR scheduled.
```

---

### P1: Metrics Collection Failure

**Symptoms:**
- Prometheus scrape failures
- Gaps in metric data
- Stale metrics warnings

**Diagnosis:**
```bash
# Check Prometheus targets
curl http://localhost:9090/api/v1/targets | jq '.data.activeTargets[] | select(.health != "up")'

# Check service discovery
curl http://localhost:9090/api/v1/targets/metadata | jq '.data'

# Test ECS service discovery
aws ecs list-tasks --cluster <CLUSTER_NAME> --region us-east-1
aws ecs describe-tasks --cluster <CLUSTER_NAME> --tasks <TASK_ARN> --region us-east-1
```

**Recovery:**
```bash
# 1. Verify IAM permissions
aws sts get-caller-identity
# Instance profile must have ecs:ListTasks, ecs:DescribeTasks, ec2:DescribeInstances

# 2. Check Prometheus config
docker exec -it prometheus promtool check config /etc/prometheus/prometheus.yml

# 3. Reload Prometheus
docker exec prometheus kill -HUP 1
# Or full restart:
docker-compose restart prometheus

# 4. Verify scraping resumed
# Check Prometheus UI targets page
```

---

### P1: Log Ingestion Failure

**Symptoms:**
- No new logs in Loki
- Promtail errors in logs
- CloudWatch logs not being scraped

**Diagnosis:**
```bash
# Check Promtail status
docker-compose logs promtail --tail=100

# Check CloudWatch logs exist
aws logs describe-log-groups --region us-east-1
aws logs describe-log-streams \
  --log-group-name /ecs/my-service \
  --region us-east-1

# Test Promtail config
docker run --rm -v /opt/observability/promtail:/etc/promtail \
  grafana/promtail:latest -config.file=/etc/promtail/promtail-config.production.yml -dry-run
```

**Recovery:**
```bash
# 1. Verify IAM permissions for CloudWatch Logs
# Need: logs:DescribeLogGroups, logs:GetLogEvents

# 2. Check VPC endpoint connectivity (if using)
aws ec2 describe-vpc-endpoints --region us-east-1

# 3. Restart Promtail
docker-compose restart promtail

# 4. Verify logs flowing
# Grafana Explore (Loki):
count_over_time({job=~".+"}[1m])
```

---

### P1: Dashboard/Query Performance Degradation

**Symptoms:**
- Dashboards loading slowly (>10s)
- Query timeouts
- High memory usage on Prometheus

**Diagnosis:**
```bash
# Check Prometheus memory usage
docker stats prometheus --no-stream

# Check query stats
curl http://localhost:9090/api/v1/status/tsdb | jq

# Identify slow queries
docker logs prometheus 2>&1 | grep -i "slow query"

# Check cardinality
curl http://localhost:9090/api/v1/status/tsdb | jq '.data.seriesCountByMetricName'
```

**Recovery:**
```bash
# 1. Reduce retention if too long
# Edit prometheus.yml:
# --storage.tsdb.retention.time=7d

# 2. Increase instance size
# Via AWS console: Stop instance, change type to t3a.large, start

# 3. Optimize queries in dashboards
# Use recording rules for expensive queries

# 4. Reduce scrape frequency
# Edit prometheus.yml scrape_interval to 60s instead of 30s

# 5. Clean up old data
docker exec -it prometheus \
  promtool tsdb list /prometheus --human-readable
```

---

## Service-Specific Runbooks

### Grafana Issues

**Problem: Admin Locked Out**
```bash
# Reset admin password
docker exec -it grafana grafana-cli admin reset-admin-password newpassword123

# Or via database (if using RDS)
docker exec -it grafana sqlite3 /var/lib/grafana/grafana.db
# UPDATE user SET password='new_hashed_password' WHERE login='admin';
```

**Problem: Dashboard Provisioning Failed**
```bash
# Check provisioning logs
docker logs grafana 2>&1 | grep provisioning

# Validate dashboard JSON
cat /opt/observability/grafana/provisioning/dashboards/*.json | jq .

# Manually re-provision
docker exec grafana curl -X POST http://localhost:3000/api/admin/provisioning/dashboards/reload \
  -H "Authorization: Bearer YOUR_API_KEY"
```

**Problem: Data Source Not Working**
```bash
# Test Prometheus connectivity from Grafana container
docker exec grafana curl http://prometheus:9090/api/v1/query?query=up

# Check datasource config
docker exec grafana cat /etc/grafana/provisioning/datasources/datasources.yml

# Restart Grafana
docker-compose restart grafana
```

---

### Prometheus Issues

**Problem: High Memory Usage**
```bash
# Check memory stats
curl http://localhost:9090/api/v1/status/tsdb | jq '.data.seriesCountByMetricName'

# Reduce retention
docker-compose stop prometheus
# Edit docker-compose.prod.yml to add:
# --storage.tsdb.retention.time=7d
docker-compose up -d prometheus

# Or increase EC2 instance memory
```

**Problem: Alert Rules Not Firing**
```bash
# Check rules
curl http://localhost:9090/api/v1/rules | jq

# Validate rules file
docker run --rm -v /opt/observability/prometheus:/etc/prometheus \
  prom/prometheus promtool check rules /etc/prometheus/alerts.yml

# Reload config
curl -X POST http://localhost:9090/-/reload

# Check Alertmanager connectivity
curl http://localhost:9090/api/v1/alertmanagers
```

---

### Loki Issues

**Problem: S3 Access Denied**
```bash
# Check IAM role/instance profile
aws sts get-caller-identity

# Verify S3 bucket policy
aws s3api get-bucket-policy --bucket your-loki-bucket

# Test S3 access
aws s3 ls s3://your-loki-bucket/

# Check Loki logs for errors
docker logs loki 2>&1 | grep -i "s3\|denied\|error"
```

**Problem: Compactor Not Running**
```bash
# Check compactor logs
docker logs loki 2>&1 | grep compactor

# Verify S3 objects
aws s3 ls s3://your-loki-bucket/index/ --recursive
aws s3 ls s3://your-loki-bucket/chunks/ --recursive

# Manually trigger compaction (if supported)
# Restart Loki
docker-compose restart loki
```

---

## Escalation Procedures

### Escalation Matrix

| Issue Type | L1 (Engineer) | L2 (Senior Engineer) | L3 (Architect) |
|------------|---------------|---------------------|----------------|
| Service restart | ✓ | | |
| Configuration change | ✓ | | |
| Infrastructure change | | ✓ | |
| Architecture decision | | | ✓ |
| Security incident | | ✓ | ✓ |

### Escalation Contacts

```yaml
Level 1:
  - On-call Engineer: PagerDuty rotation
  - Response time: 15 minutes
  - Actions: Service restarts, log analysis, basic troubleshooting

Level 2:
  - Senior Engineer: Escalate after 30 min if no resolution
  - Contact: Slack @senior-oncall or PagerDuty escalation
  - Actions: Infrastructure changes, complex debugging

Level 3:
  - Platform Architect: Escalate for architectural decisions
  - Contact: Phone +1-xxx-xxx-xxxx
  - Actions: Design changes, vendor engagement

Management:
  - Engineering Manager: Major outages (P0) > 1 hour
  - VP Engineering: Customer-impacting outages > 2 hours
```

---

## Post-Incident Reviews (PIR)

### Timeline Template

```markdown
# Post-Incident Review: [INCIDENT_TITLE]

**Date:** YYYY-MM-DD
**Severity:** P0/P1/P2
**Duration:** X hours Y minutes
**Impact:** Describe customer/business impact

## Timeline (All times UTC)

- 13:45 - Alert fired: GrafanaDown
- 13:47 - Engineer paged via PagerDuty
- 13:50 - Incident declared in #incidents
- 14:00 - Root cause identified: Disk full
- 14:15 - Mitigation deployed: Disk cleanup
- 14:30 - Services restored
- 14:45 - Monitoring shows stability
- 15:00 - Incident closed

## Root Cause

EC2 instance ran out of disk space (100% used) due to:
1. No log rotation configured
2. Prometheus retention set too high (30 days)
3. No disk space monitoring/alerting

## Impact

- Full observability platform outage
- No metrics/logs/traces for 1 hour
- 3 critical production alerts missed
- Engineering team unable to debug unrelated issue

## Resolution

- Manually cleaned up old logs and Prometheus data
- Reconfigured Prometheus retention to 7 days
- Implemented log rotation via logrotate
- Added disk space monitoring alert

## Action Items

| Action | Owner | Due Date | Status |
|--------|-------|----------|--------|
| Implement automated disk cleanup cron | @engineer1 | 2024-01-15 | ✓ Done |
| Add CloudWatch disk space alarm | @engineer2 | 2024-01-10 | ✓ Done |
| Document disk maintenance runbook | @engineer3 | 2024-01-20 | In Progress |
| Increase EBS volume size | @engineer4 | 2024-01-25 | Pending |

## Lessons Learned

**What went well:**
- Fast detection (alert fired within 2 minutes)
- Clear escalation process
- Good communication in #incidents channel

**What didn't go well:**
- No proactive monitoring for disk space
- Documentation unclear on disk cleanup procedures
- Single point of failure (one EC2 instance)

**Future improvements:**
- Implement high availability (multi-AZ)
- Add more proactive monitoring
- Automate common recovery procedures
```

---

## References

- [Alertmanager Notification Templates](../alertmanager/alertmanager.production.yml)
- [Prometheus Alerts](../prometheus/alerts.yml)
- [Architecture Diagrams](./ARCHITECTURE.md)
- [Disaster Recovery Plan](./DISASTER-RECOVERY.md)
