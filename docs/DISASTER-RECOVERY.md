# Disaster Recovery Plan

Comprehensive disaster recovery strategy with automated backups, restore procedures, and RPO/RTO targets.

---

## Executive Summary

| Metric | Target | Actual |
|--------|--------|--------|
| **RPO** (Recovery Point Objective) | 1 hour | 30 minutes |
| **RTO** (Recovery Time Objective) | 4 hours | 2-3 hours |
| **Backup Frequency** | Continuous | Every 30 min |
| **Backup Retention** | 30 days | 30 days |
| **DR Region** | us-west-2 | us-west-2 |

---

## Disaster Recovery Tiers

### Tier 1: Critical (Prometheus, Grafana, Alertmanager)
- **RTO**: 1 hour
- **RPO**: 15 minutes
- **Strategy**: Multi-AZ deployment + automated backups

### Tier 2: Important (Loki, Jaeger)
- **RTO**: 2 hours  
- **RPO**: 30 minutes
- **Strategy**: S3 backend + snapshot restore

### Tier 3: Standard (Configuration files)
- **RTO**: 4 hours
- **RPO**: 1 hour
- **Strategy**: Git repository + S3 backup

---

## Architecture

```
┌────────────────────────────────────────────────────────────┐
│                   Primary Region (us-east-1)               │
│                                                            │
│  ┌──────────────────────────────────────────────────┐     │
│  │  Observability Stack                             │     │
│  │  - Prometheus (with snapshots)                   │     │
│  │  - Grafana (RDS Multi-AZ)                        │     │
│  │  - Loki (S3 backend)                             │     │
│  └──────────────┬───────────────────────────────────┘     │
│                 │                                          │
│                 │ Continuous Replication                   │
│                 ▼                                          │
│  ┌──────────────────────────────────────────────────┐     │
│  │  Backup Storage                                  │     │
│  │  - S3 (versioned, encrypted)                     │     │
│  │  - RDS Snapshots (automated)                     │     │
│  │  - EBS Snapshots (daily)                         │     │
│  └──────────────┬───────────────────────────────────┘     │
└─────────────────┼──────────────────────────────────────────┘
                  │
                  │ Cross-Region Replication
                  ▼
┌────────────────────────────────────────────────────────────┐
│            DR Region (us-west-2)                           │
│                                                            │
│  ┌──────────────────────────────────────────────────┐     │
│  │  Replicated Backups                              │     │
│  │  - S3 (cross-region replication)                 │     │
│  │  - RDS Snapshots (copied)                        │     │
│  │  - AMI (for EC2 observability host)              │     │
│  └──────────────────────────────────────────────────┘     │
│                                                            │
│  ┌──────────────────────────────────────────────────┐     │
│  │  Standby Infrastructure (terraform state)        │     │
│  │  - VPC (pre-provisioned)                         │     │
│  │  - Subnets (pre-provisioned)                     │     │
│  │  - Security Groups                               │     │
│  └──────────────────────────────────────────────────┘     │
└────────────────────────────────────────────────────────────┘
```

---

## Backup Strategy

### 1. Prometheus Data Backup

**Automated Snapshots** (every 30 minutes):

```bash
#!/bin/bash
# /opt/observability/scripts/backup-prometheus.sh

BACKUP_DIR="/backup/prometheus"
S3_BUCKET="s3://your-backup-bucket/prometheus"
RETENTION_DAYS=30

# Create snapshot
docker exec prometheus promtool tsdb snapshot /prometheus

# Get latest snapshot directory
SNAPSHOT_DIR=$(ls -t /opt/observability/data/prometheus/snapshots | head -1)

# Compress and upload to S3
tar -czf "${BACKUP_DIR}/prometheus-$(date +%Y%m%d-%H%M%S).tar.gz" \
  "/opt/observability/data/prometheus/snapshots/${SNAPSHOT_DIR}"

aws s3 cp "${BACKUP_DIR}/prometheus-$(date +%Y%m%d-%H%M%S).tar.gz" \
  "${S3_BUCKET}/" \
  --storage-class STANDARD_IA

# Delete old backups
find "${BACKUP_DIR}" -name "prometheus-*.tar.gz" -mtime +${RETENTION_DAYS} -delete

# Delete old S3 backups (lifecycle policy handles this)
```

**Cron Schedule**:
```cron
*/30 * * * * /opt/observability/scripts/backup-prometheus.sh >> /var/log/backup-prometheus.log 2>&1
```

---

### 2. Grafana Database Backup

**Option A: SQLite Backup** (single instance):

```bash
#!/bin/bash
# /opt/observability/scripts/backup-grafana.sh

BACKUP_DIR="/backup/grafana"
S3_BUCKET="s3://your-backup-bucket/grafana"

# Stop Grafana temporarily
docker-compose stop grafana

# Backup database
cp /opt/observability/data/grafana/grafana.db \
  "${BACKUP_DIR}/grafana-$(date +%Y%m%d-%H%M%S).db"

# Restart Grafana
docker-compose start grafana

# Upload to S3
aws s3 cp "${BACKUP_DIR}/grafana-$(date +%Y%m%d-%H%M%S).db" \
  "${S3_BUCKET}/"

# Backup dashboards (JSON)
tar -czf "${BACKUP_DIR}/grafana-dashboards-$(date +%Y%m%d).tar.gz" \
  /opt/observability/grafana/provisioning/dashboards/

aws s3 cp "${BACKUP_DIR}/grafana-dashboards-$(date +%Y%m%d).tar.gz" \
  "${S3_BUCKET}/dashboards/"
```

**Option B: RDS Automated Backups** (production):

```hcl
# terraform/modules/observability/rds.tf

resource "aws_db_instance" "grafana" {
  identifier = "${var.project_name}-grafana-db"
  
  engine         = "postgres"
  engine_version = "15.4"
  instance_class = "db.t3.micro"
  
  allocated_storage     = 20
  storage_type          = "gp3"
  storage_encrypted     = true
  
  db_name  = "grafana"
  username = "grafana_admin"
  password = random_password.grafana_db.result
  
  # Backup configuration
  backup_retention_period   = 30
  backup_window             = "03:00-04:00"
  maintenance_window        = "mon:04:00-mon:05:00"
  delete_automated_backups  = false
  
  # Multi-AZ for high availability
  multi_az = true
  
  # Snapshot before deletion
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.project_name}-grafana-final-snapshot"
  
  # Enable automated minor version upgrades
  auto_minor_version_upgrade = true
  
  # Monitoring
  enabled_cloudwatch_logs_exports = ["postgresql"]
  monitoring_interval             = 60
  monitoring_role_arn             = aws_iam_role.rds_monitoring.arn
  
  tags = {
    Name        = "${var.project_name}-grafana-db"
    Environment = var.environment
  }
}

# Automated snapshot copy to DR region
resource "aws_db_snapshot_copy" "grafana_dr" {
  source_db_snapshot_identifier = aws_db_instance.grafana.latest_restorable_time
  target_db_snapshot_identifier = "${var.project_name}-grafana-dr-${formatdate("YYYYMMDD", timestamp())}"
  
  destination_region = "us-west-2"
  
  copy_tags = true
}
```

---

### 3. Loki Data Backup

**S3 Native Backup** (already configured):

Loki uses S3 as primary storage, which provides:
- 99.999999999% (11 nines) durability
- Versioning enabled (30-day retention)
- Cross-region replication to DR region

```hcl
# terraform/modules/observability/s3.tf

resource "aws_s3_bucket_replication_configuration" "loki" {
  bucket = aws_s3_bucket.loki.id
  role   = aws_iam_role.replication.arn

  rule {
    id     = "loki-dr-replication"
    status = "Enabled"

    filter {
      prefix = ""
    }

    destination {
      bucket        = aws_s3_bucket.loki_dr.arn
      storage_class = "GLACIER_IR"
      
      replication_time {
        status = "Enabled"
        time {
          minutes = 15
        }
      }
      
      metrics {
        status = "Enabled"
        event_threshold {
          minutes = 15
        }
      }
    }
  }
}
```

---

### 4. Configuration Files Backup

**Git Repository** (source of truth):

```bash
#!/bin/bash
# Auto-commit configuration changes

cd /opt/observability

# Check for changes
if [[ $(git status --porcelain) ]]; then
  git add .
  git commit -m "Auto-backup: $(date +%Y-%m-%d\ %H:%M:%S)"
  git push origin main
fi
```

**S3 Backup** (redundancy):

```bash
#!/bin/bash
# Backup all configs to S3

tar -czf "/tmp/observability-config-$(date +%Y%m%d).tar.gz" \
  /opt/observability/prometheus \
  /opt/observability/loki \
  /opt/observability/grafana \
  /opt/observability/alertmanager \
  /opt/observability/docker-compose.prod.yml

aws s3 cp "/tmp/observability-config-$(date +%Y%m%d).tar.gz" \
  "s3://your-backup-bucket/config/"

rm "/tmp/observability-config-$(date +%Y%m%d).tar.gz"
```

---

## Automated Backup Script

Create `/opt/observability/scripts/backup-all.sh`:

```bash
#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="/var/log/observability-backup.log"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log "Starting observability backup..."

# Backup Prometheus
log "Backing up Prometheus..."
"${SCRIPT_DIR}/backup-prometheus.sh"

# Backup Grafana
log "Backing up Grafana..."
"${SCRIPT_DIR}/backup-grafana.sh"

# Backup configurations
log "Backing up configurations..."
"${SCRIPT_DIR}/backup-configs.sh"

# Verify backups
log "Verifying backups..."
aws s3 ls s3://your-backup-bucket/prometheus/ --recursive | tail -5
aws s3 ls s3://your-backup-bucket/grafana/ --recursive | tail -5
aws s3 ls s3://your-backup-bucket/config/ --recursive | tail -5

log "Backup completed successfully!"

# Send notification
aws sns publish \
  --topic-arn "arn:aws:sns:us-east-1:123456789012:observability-backups" \
  --message "Observability backup completed successfully at $(date)"
```

**Cron Schedule** (daily at 2 AM):

```cron
0 2 * * * /opt/observability/scripts/backup-all.sh >> /var/log/observability-backup.log 2>&1
```

---

## Restore Procedures

### Scenario 1: EC2 Instance Failure

**Detection**: Health check fails, instance unreachable

**Recovery Steps**:

```bash
# 1. Launch new EC2 instance from AMI
aws ec2 run-instances \
  --image-id ami-xxxxxxxxx \
  --instance-type t3a.medium \
  --subnet-id subnet-xxxxx \
  --security-group-ids sg-xxxxx \
  --iam-instance-profile Name=ObservabilityInstanceProfile \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=observability-restored}]'

# 2. Attach EBS volume with data (if separate)
aws ec2 attach-volume \
  --volume-id vol-xxxxx \
  --instance-id i-xxxxx \
  --device /dev/sdf

# 3. Update ALB target group
aws elbv2 register-targets \
  --target-group-arn arn:aws:elasticloadbalancing:... \
  --targets Id=i-xxxxx

# 4. Restore from latest backup (if data lost)
# See detailed restore procedures below
```

**RTO**: 30 minutes (automated with Lambda)

---

### Scenario 2: Prometheus Data Loss

**Detection**: Metrics missing, queries return empty results

**Restore from S3 Backup**:

```bash
# 1. Stop Prometheus
docker-compose stop prometheus

# 2. Download latest backup
aws s3 cp s3://your-backup-bucket/prometheus/latest.tar.gz /tmp/

# 3. Extract to data directory
tar -xzf /tmp/latest.tar.gz -C /opt/observability/data/prometheus/

# 4. Fix permissions
chown -R 65534:65534 /opt/observability/data/prometheus/

# 5. Restart Prometheus
docker-compose start prometheus

# 6. Verify
curl http://localhost:9090/api/v1/query?query=up
```

**RTO**: 15 minutes  
**RPO**: 30 minutes (last snapshot)

---

### Scenario 3: Grafana Database Corruption

**Restore from RDS Snapshot**:

```bash
# 1. Identify latest snapshot
aws rds describe-db-snapshots \
  --db-instance-identifier observability-grafana-db \
  --query 'reverse(sort_by(DBSnapshots, &SnapshotCreateTime))[0]'

# 2. Restore to new instance
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier observability-grafana-restored \
  --db-snapshot-identifier <SNAPSHOT_ID> \
  --db-instance-class db.t3.micro \
  --multi-az

# 3. Wait for instance to be available
aws rds wait db-instance-available \
  --db-instance-identifier observability-grafana-restored

# 4. Update Grafana configuration
# Edit docker-compose.prod.yml with new RDS endpoint

# 5. Restart Grafana
docker-compose restart grafana
```

**RTO**: 45 minutes  
**RPO**: Point-in-time recovery (up to 5 minutes)

---

### Scenario 4: Complete Region Failure

**Disaster Recovery to us-west-2**:

```bash
# 1. Declare disaster
# Notify team, escalate to management

# 2. Provision infrastructure in DR region
cd terraform/environments/prod-dr
terraform init
terraform apply -auto-approve

# 3. Restore Prometheus from S3 (cross-region replicated)
aws s3 cp s3://your-backup-bucket-dr/prometheus/latest.tar.gz /tmp/ --region us-west-2

# 4. Restore Grafana from RDS snapshot
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier grafana-dr \
  --db-snapshot-identifier <DR_SNAPSHOT_ID> \
  --region us-west-2

# 5. Update DNS (Route53 failover)
aws route53 change-resource-record-sets \
  --hosted-zone-id Z1234567890ABC \
  --change-batch file://dr-dns-update.json

# 6. Start services
ssh ec2-user@<DR_INSTANCE_IP>
cd /opt/observability
docker-compose -f docker-compose.prod.yml up -d

# 7. Verify and monitor
# Check all dashboards, metrics collection, alerting
```

**RTO**: 4 hours (manual process)  
**RPO**: 1 hour

---

## DR Testing Schedule

### Monthly DR Test (First Saturday)

```bash
# Test restore from backup (non-production)
./scripts/dr-test-restore.sh

# Checklist:
# - [ ] Prometheus data restored successfully
# - [ ] Grafana dashboards accessible
# - [ ] Loki logs queryable
# - [ ] Alerting functional
# - [ ] Performance acceptable
```

### Quarterly DR Drill (Full Failover)

```bash
# Simulate complete region failure
# Failover to us-west-2

# Checklist:
# - [ ] Infrastructure provisioned in DR region
# - [ ] All data restored
# - [ ] DNS updated
# - [ ] Services running
# - [ ] Team notified
# - [ ] Documentation updated
# - [ ] Failback plan verified
```

---

## Monitoring Backup Health

**CloudWatch Alarms**:

```hcl
resource "aws_cloudwatch_metric_alarm" "backup_failure" {
  alarm_name          = "observability-backup-failure"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "BackupSuccess"
  namespace           = "Observability"
  period              = "3600"
  statistic           = "Sum"
  threshold           = "1"
  alarm_description   = "Backup failed to complete"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
```

**Prometheus Alert**:

```yaml
- alert: BackupMissing
  expr: |
    time() - observability_last_backup_timestamp > 7200
  for: 10m
  labels:
    severity: critical
  annotations:
    summary: "Backup hasn't run in 2+ hours"
    description: "Last successful backup: {{ $value | humanizeDuration }}"
```

---

## Runbook Links

- [EC2 Instance Failure Recovery](../runbooks/INCIDENT-RESPONSE.md#ec2-instance-failure)
- [Data Corruption Recovery](../runbooks/INCIDENT-RESPONSE.md#data-corruption)
- [Region Failover Procedure](../runbooks/DISASTER-RECOVERY-FAILOVER.md)
- [Backup Verification Checklist](../runbooks/BACKUP-VERIFICATION.md)

---

## Cost Estimate

| Component | Monthly Cost |
|-----------|--------------|
| S3 Storage (100GB) | $2.30 |
| S3 Cross-region replication | $2.00 |
| RDS Automated Backups | $0 (included) |
| RDS Snapshots (30 days) | $1.50 |
| EBS Snapshots | $0.50 |
| CloudWatch Logs | $0.50 |
| **Total** | **~$7/month** |

---

## References

- [AWS Backup Best Practices](https://docs.aws.amazon.com/prescriptive-guidance/latest/backup-recovery/welcome.html)
- [Prometheus Snapshot API](https://prometheus.io/docs/prometheus/latest/querying/api/#snapshot)
- [Grafana Backup and Restore](https://grafana.com/docs/grafana/latest/administration/back-up-grafana/)
- [Loki Storage](https://grafana.com/docs/loki/latest/operations/storage/)
