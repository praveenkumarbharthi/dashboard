# Cost Tracking and Optimization Guide

Comprehensive cost monitoring, optimization strategies, and budget alerts for AWS observability infrastructure.

---

## Cost Summary

### Monthly Cost Breakdown (Estimated)

| Component | Spec | Monthly Cost (USD) |
|-----------|------|---------------------|
| **Compute** |  | |
| EC2 Observability Host | t3a.medium | $30.37 |
| ECS Fargate Tasks (3 services) | 0.5 vCPU, 1GB | $21.60 |
| **Storage** |  | |
| Loki S3 Bucket | 100GB Standard-IA | $1.25 |
| Prometheus EBS | 50GB gp3 | $4.00 |
| Grafana EBS | 20GB gp3 | $1.60 |
| Backups S3 | 50GB | $1.15 |
| **Networking** |  | |
| ALB | 1 ALB | $22.00 |
| NAT Gateway | 1 NAT (single-AZ) | $32.85 |
| Data Transfer | 100GB outbound | $9.00 |
| **Database** (if using RDS) |  | |
| Grafana RDS | db.t3.micro | $15.33 |
| **VPC** | VPC endpoints (optional) | $7.20 |
| **Monitoring** |  | |
| CloudWatch Logs | 10GB ingestion | $5.03 |
| CloudWatch Metrics | Custom metrics | $3.00 |
| **WAF** (optional) | Web ACL + rules | $10.00 |
| **Secrets Manager** | 4 secrets | $1.60 |
| **Disaster Recovery** | Backups + replication | $7.00 |
| | | |
| **TOTAL (Production)** | | **$172.98/month** |
| **TOTAL (Dev - optimized)** | | **$55.00/month** |

---

## Cost Optimization Strategies

### 1. Compute Optimization

#### EC2 Instance Rightsizing

```bash
# Analyze CloudWatch metrics to identify underutilized instances
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=InstanceId,Value=i-xxxxx \
  --start-time 2024-01-01T00:00:00Z \
  --end-time 2024-01-31T23:59:59Z \
  --period 3600 \
  --statistics Average

# If avg CPU < 20%, consider downsizing to t3a.small (saves ~$15/month)
```

**Recommendations**:
- Dev environment: `t3a.small` ($15/month)
- Staging: `t3a.medium` ($30/month)
- Production: `t3a.large` with auto-scaling ($60/month)

#### Savings Plans / Reserved Instances

```bash
# 1-year partial upfront RI savings
# t3a.medium: $30.37/month → $18.25/month (40% savings)
# Annual savings: ~$145

aws ec2 purchase-reserved-instances-offering \
  --reserved-instances-offering-id <offering-id> \
  --instance-count 1
```

#### ECS Fargate Spot

Use Fargate Spot for non-critical tasks (70% cost reduction):

```hcl
# terraform/modules/ecs-cluster/main.tf

capacity_provider_strategy {
  capacity_provider = "FARGATE_SPOT"
  weight            = 4
  base              = 0
}

capacity_provider_strategy {
  capacity_provider = "FARGATE"
  weight            = 1
  base              = 1
}
```

**Savings**: $15/month (70% of non-critical tasks on Spot)

---

### 2. Storage Optimization

#### S3 Intelligent-Tiering

```hcl
resource "aws_s3_bucket_lifecycle_configuration" "loki_optimization" {
  bucket = aws_s3_bucket.loki.id

  rule {
    id     = "intelligent-tiering"
    status = "Enabled"

    transition {
      days          = 30
      storage_class = "INTELLIGENT_TIERING"
    }

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = 365
    }
  }
}
```

**Savings**: 40-50% on storage after 30 days (~$15/month for 100GB)

#### Prometheus Data Retention

Reduce retention from 30 days to 7 days:

```yaml
# prometheus.yml
global:
  scrape_interval: 60s  # Increase from 30s
  
storage:
  tsdb:
    retention.time: 7d  # Reduce from 30d
    retention.size: 10GB
```

**Savings**: Reduce EBS size from 50GB to 20GB = $2.40/month

#### Loki Log Retention

```yaml
# loki-config.production.yml
limits_config:
  retention_period: 744h  # 31 days → 168h (7 days)
```

**Savings**: 75% reduction in S3 storage = ~$3/month

---

### 3. Network Optimization

#### Single NAT Gateway (Dev/Staging)

For non-production environments:

```hcl
module "networking" {
  source = "../../modules/networking"
  
  enable_nat_gateway = true
  single_nat_gateway = true  # Saves 2 NAT gateways
}
```

**Savings**: $65/month (2 NAT gateways eliminated)

#### VPC Endpoints

Eliminate NAT Gateway traffic to AWS services:

```hcl
# S3 Gateway Endpoint (FREE)
resource "aws_vpc_endpoint" "s3" {
  vpc_id       = var.vpc_id
  service_name = "com.amazonaws.${var.aws_region}.s3"
}

# CloudWatch Logs Interface Endpoint ($7.20/month)
# But saves data transfer costs if high volume
```

**Savings**: $5-10/month in data transfer costs (if >50GB/month to S3)

#### Data Transfer Optimization

```yaml
# Use S3 Transfer Acceleration only when needed
# Compress logs before shipping to Loki
# Use CloudWatch Logs Insights instead of downloading logs
```

---

### 4. Monitoring Cost Optimization

#### CloudWatch Logs Optimization

```bash
# Use log groups with retention policies
aws logs put-retention-policy \
  --log-group-name /ecs/my-service \
  --retention-in-days 7

# Filter logs at source (reduce ingestion)
# In ECS task definition:
"logConfiguration": {
  "logDriver": "awslogs",
  "options": {
    "awslogs-filter-pattern": "[ERROR, WARN, FATAL]"  # Only errors
  }
}
```

**Savings**: 70% reduction in log ingestion = $3.50/month

#### Custom Metrics Optimization

```python
# Batch metric submissions (reduce API calls)
from prometheus_client import CollectorRegistry, Gauge, push_to_gateway

# Instead of pushing every metric individually:
# Push in batches every 60 seconds
```

**Savings**: $2/month in CloudWatch API costs

---

### 5. Development Environment Optimization

```yaml
# docker-compose.dev.yml - Minimal resource allocation

version: '3.8'
services:
  prometheus:
    deploy:
      resources:
        limits:
          memory: 512M  # Reduce from 2GB
          
  grafana:
    deploy:
      resources:
        limits:
          memory: 256M  # Reduce from 1GB
          
  loki:
    deploy:
      resources:
        limits:
          memory: 512M  # Reduce from 2GB
```

**Dev Environment Total**: $55/month (vs $173 prod)

---

## Cost Monitoring Dashboard

### Grafana Cost Dashboard

Create `grafana/provisioning/dashboards/aws-cost-dashboard.json`:

Panels:
1. **Total Monthly Cost** (gauge)
2. **Cost by Service** (pie chart)
3. **Cost Trend** (time series)
4. **Top 10 Resources by Cost** (table)
5. **Budget vs Actual** (bar chart)

### CloudWatch Billing Metrics

```hcl
resource "aws_cloudwatch_metric_alarm" "billing_alert" {
  alarm_name          = "observability-monthly-cost-alert"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = "21600"  # 6 hours
  statistic           = "Maximum"
  threshold           = "200"  # Alert if exceeds $200/month
  alarm_description   = "Alert when monthly costs exceed budget"
  alarm_actions       = [aws_sns_topic.billing_alerts.arn]

  dimensions = {
    Currency = "USD"
  }
}
```

---

## AWS Cost Explorer Integration

### Terraform Cost Tags

```hcl
# All resources tagged automatically
provider "aws" {
  default_tags {
    tags = {
      Project    = "observability"
      CostCenter = "engineering"
      Environment = var.environment
    }
  }
}

# Query costs by tag
aws ce get-cost-and-usage \
  --time-period Start=2024-01-01,End=2024-01-31 \
  --granularity MONTHLY \
  --metrics UnblendedCost \
  --group-by Type=TAG,Key=Project
```

### Cost Allocation Report

```bash
# Enable Cost Allocation Tags
aws ce update-cost-allocation-tags-status \
  --cost-allocation-tags-status \
    TagKey=Project,Status=Active \
    TagKey=Environment,Status=Active \
    TagKey=CostCenter,Status=Active

# Generate monthly report
aws ce get-cost-and-usage \
  --time-period Start=2024-01-01,End=2024-01-31 \
  --granularity DAILY \
  --metrics BlendedCost UnblendedCost \
  --group-by Type=SERVICE \
  --output json > cost-report-january.json
```

---

## Budget Alerts

### AWS Budgets Configuration

```hcl
resource "aws_budgets_budget" "observability" {
  name              = "observability-monthly-budget"
  budget_type       = "COST"
  limit_amount      = "200"
  limit_unit        = "USD"
  time_unit         = "MONTHLY"

  cost_filters = {
    TagKeyValue = "user:Project$observability"
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = ["team@example.com"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = ["team@example.com", "management@example.com"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 90
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = ["team@example.com"]
  }
}
```

---

## Cost Anomaly Detection

```hcl
resource "aws_ce_anomaly_monitor" "observability" {
  name              = "ObservabilityAnomalyMonitor"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "observability" {
  name      = "ObservabilityAnomalySubscription"
  frequency = "DAILY"

  monitor_arn_list = [
    aws_ce_anomaly_monitor.observability.arn,
  ]

  subscriber {
    type    = "EMAIL"
    address = "team@example.com"
  }

  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      values        = ["50"]  # Alert if anomaly > $50
      match_options = ["GREATER_THAN_OR_EQUAL"]
    }
  }
}
```

---

## Cost Optimization Automation

### Lambda Function for Rightsizing

```python
# lambda/cost-optimizer.py

import boto3
import datetime

cloudwatch = boto3.client('cloudwatch')
ec2 = boto3.client('ec2')

def lambda_handler(event, context):
    # Get all running instances with tag Project=observability
    instances = ec2.describe_instances(
        Filters=[
            {'Name': 'tag:Project', 'Values': ['observability']},
            {'Name': 'instance-state-name', 'Values': ['running']}
        ]
    )
    
    recommendations = []
    
    for reservation in instances['Reservations']:
        for instance in reservation['Instances']:
            instance_id = instance['InstanceId']
            instance_type = instance['InstanceType']
            
            # Get CPU utilization for last 30 days
            response = cloudwatch.get_metric_statistics(
                Namespace='AWS/EC2',
                MetricName='CPUUtilization',
                Dimensions=[{'Name': 'InstanceId', 'Value': instance_id}],
                StartTime=datetime.datetime.now() - datetime.timedelta(days=30),
                EndTime=datetime.datetime.now(),
                Period=86400,  # 1 day
                Statistics=['Average']
            )
            
            avg_cpu = sum([dp['Average'] for dp in response['Datapoints']]) / len(response['Datapoints'])
            
            # Recommend downsize if avg CPU < 20%
            if avg_cpu < 20:
                recommendations.append({
                    'instance_id': instance_id,
                    'current_type': instance_type,
                    'avg_cpu': avg_cpu,
                    'recommendation': 'Downsize to smaller instance type'
                })
    
    # Send SNS notification with recommendations
    if recommendations:
        sns = boto3.client('sns')
        sns.publish(
            TopicArn='arn:aws:sns:us-east-1:123456789012:cost-optimization',
            Subject='Cost Optimization Recommendations',
            Message=str(recommendations)
        )
    
    return recommendations
```

**Schedule**: Weekly via CloudWatch Events

---

## Spot Instance Strategy (Advanced)

For dev/staging observability hosts:

```hcl
resource "aws_spot_instance_request" "observability_dev" {
  ami           = data.aws_ami.amazon_linux_2.id
  instance_type = "t3a.medium"
  spot_price    = "0.015"  # ~50% discount
  
  # Auto-terminate after 24 hours (dev environment)
  block_duration_minutes = 1440
  
  tags = {
    Name = "observability-dev-spot"
  }
}
```

**Savings**: ~$15/month for dev environment

---

## Cost Optimization Checklist

### Monthly Review

- [ ] Review AWS Cost Explorer for anomalies
- [ ] Check CloudWatch metrics for underutilized resources
- [ ] Verify S3 lifecycle policies are working
- [ ] Review log retention policies
- [ ] Analyze data transfer costs
- [ ] Check for idle resources
- [ ] Review Reserved Instance utilization

### Quarterly Review

- [ ] Evaluate Reserved Instance / Savings Plan opportunities
- [ ] Review and optimize ECS task definitions
- [ ] Assess NAT Gateway usage (consider VPC endpoints)
- [ ] Audit CloudWatch Logs ingestion volumes
- [ ] Review and cleanup unused AMIs/snapshots
- [ ] Optimize Prometheus/Loki retention policies

---

## ROI Analysis

### Cost of Downtime vs Monitoring Costs

| Scenario | Cost of Downtime | Monitoring Cost | ROI |
|----------|------------------|-----------------|-----|
| 1hr outage prevented/month | $10,000 | $173/month | 5,700% |
| Early detection (reduce MTTR 50%) | $5,000 saved | $173/month | 2,800% |
| Proactive capacity planning | $2,000 saved | $173/month | 1,000% |

**Conclusion**: Even at $200/month, observability platform provides significant ROI

---

## References

- [AWS Cost Optimization Best Practices](https://aws.amazon.com/pricing/cost-optimization/)
- [AWS Cost Explorer API](https://docs.aws.amazon.com/cost-management/latest/APIReference/Welcome.html)
- [Prometheus Storage Optimization](https://prometheus.io/docs/prometheus/latest/storage/)
- [Loki Cost Optimization](https://grafana.com/blog/2021/02/16/how-to-reduce-your-grafana-loki-costs/)
