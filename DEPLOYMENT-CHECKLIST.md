# AWS Production Configuration Checklist

This checklist helps you migrate from local/dummy configuration to AWS production.

## Environment Setup (At-a-Glance)

Collect these environment-specific values before you start:

- [ ] AWS Account ID and profile name used for deployment
- [ ] AWS region (e.g., `us-east-1`)
- [ ] VPC ID and two subnet IDs for workloads
- [ ] Public CIDR(s) to allow admin access (Grafana/SSH)
- [ ] ECS cluster name (e.g., `production-ecs-cluster`)
- [ ] Loki S3 bucket name (e.g., `loki-logs-<account-id>`) and region
- [ ] Domain name and Route 53 hosted zone (optional, for HTTPS)
- [ ] ACM certificate ARN for HTTPS on ALB or reverse proxy (optional)
- [ ] EC2 key pair name for SSH (e.g., `observability-key`)
- [ ] Grafana admin password (set via env or config)

Map these into files/variables:

- `terraform/terraform.tfvars`: `aws_region`, `vpc_id`, `subnet_ids`, `host_subnet_id`, `ssh_key_name`, `allowed_cidrs`, `allowed_ssh_cidrs`
- `prometheus/prometheus.production.yml`: `ecs_sd_configs.region`, `ecs_sd_configs.cluster`, `port`
- `loki/loki-config.production.yml`: `storage_config.aws.s3`, `storage_config.aws.region`
- `promtail/promtail-config.production.yml`: `cloudwatch.region`, `log_groups`, `streams.prefix`
- `grafana/provisioning/datasources/datasources.production.yml`: external URLs or AMP/Loki Cloud settings

## Prerequisites Checklist

- [ ] AWS account with admin access
- [ ] AWS CLI installed and configured (`aws configure`)
- [ ] Terraform installed (>= 1.0)
- [ ] Docker installed (for local testing)
- [ ] SSH key pair created in AWS
- [ ] VPC with at least 2 subnets identified
- [ ] Your public IP address for security groups

## Configuration Files Checklist

### 1. Terraform Configuration
- [ ] Copy `terraform/terraform.tfvars.example` to `terraform/terraform.tfvars`
- [ ] Update `aws_region` with your AWS region
- [ ] Update `vpc_id` with your VPC ID
- [ ] Update `subnet_ids` with your subnet IDs
- [ ] Update `host_subnet_id` for EC2 host
- [ ] Update `ssh_key_name` with your EC2 key pair name
- [ ] Update `allowed_cidrs` with your IP address (not 0.0.0.0/0!)
- [ ] Update `allowed_ssh_cidrs` with your IP address

### 2. Prometheus Configuration
- [ ] Edit `prometheus/prometheus.production.yml`
- [ ] Update `region` in ECS service discovery config
- [ ] Update `cluster` name to match your ECS cluster
- [ ] Update `port` to match your application metrics port (usually 9090)
- [ ] Save and test: `promtool check config prometheus.production.yml`

### 3. Loki Configuration
- [ ] Create S3 bucket for Loki: `aws s3 mb s3://your-loki-bucket`
- [ ] Edit `loki/loki-config.production.yml`
- [ ] Update S3 URL: `s3://region/bucket-name`
- [ ] Update `region` to match your AWS region
- [ ] Ensure IAM role has S3 read/write permissions
- [ ] Save and test: `loki -config.file=loki-config.production.yml -verify-config`

### 4. Promtail Configuration
- [ ] Edit `promtail/promtail-config.production.yml`
- [ ] Update CloudWatch `region`
- [ ] Update `log_groups` with your ECS log group names
- [ ] Update `streams.prefix` to match your service names
- [ ] Ensure IAM role has CloudWatch Logs read permissions

### 5. Grafana Datasources
- [ ] Edit `grafana/provisioning/datasources/datasources.production.yml`
- [ ] Update Prometheus URL if external
- [ ] Update Loki URL if external
- [ ] Update Jaeger/Tempo URL if using different tracing
- [ ] Consider adding CloudWatch datasource

### 6. Alertmanager Configuration
- [ ] Create Slack webhook: https://api.slack.com/messaging/webhooks
- [ ] Edit `alertmanager/alertmanager.production.yml`
- [ ] Update Slack webhook URLs
- [ ] Update Slack channel names
- [ ] Configure email SMTP settings (if using email)
- [ ] Configure PagerDuty integration key (if using PagerDuty)
- [ ] Test: `amtool config routes test --config.file=alertmanager.production.yml`

### 7. Application Instrumentation
- [ ] Add Prometheus metrics endpoint to your applications (`/metrics`)
- [ ] Configure OpenTelemetry for tracing
- [ ] Update ECS task definitions with:
  - [ ] `awslogs` log driver for CloudWatch
  - [ ] Port mapping for metrics (e.g., 9090)
  - [ ] Environment variables for tracing endpoint
- [ ] Test metrics endpoint: `curl http://your-app:9090/metrics`

## Deployment Checklist

### Phase 1: Validate Environment
- [ ] Run validation script: `bash scripts/validate-aws-setup.sh`
- [ ] Fix any errors reported
- [ ] Verify AWS credentials: `aws sts get-caller-identity`
- [ ] Verify region: `aws configure get region`

### Phase 2: Create S3 Bucket
```bash
export BUCKET_NAME="loki-logs-$(aws sts get-caller-identity --query Account --output text)"
aws s3 mb s3://$BUCKET_NAME --region us-east-1
aws s3api put-bucket-versioning --bucket $BUCKET_NAME --versioning-configuration Status=Enabled
```
- [ ] S3 bucket created
- [ ] Bucket name saved for Loki config
- [ ] Versioning enabled
- [ ] Lifecycle policy set (optional)

### Phase 3: Deploy Infrastructure
```bash
cd terraform/
terraform init
terraform validate
terraform plan
terraform apply
```
- [ ] Terraform initialized
- [ ] Terraform plan reviewed
- [ ] Infrastructure deployed
- [ ] EC2 IP address noted
- [ ] ECS cluster created

### Phase 4: Deploy Monitoring Stack
```bash
# SSH to EC2 instance
ssh -i ~/.ssh/YOUR_KEY.pem ec2-user@EC2_IP

# Clone repository
git clone YOUR_REPO /opt/observability
cd /opt/observability

# Start monitoring stack
docker compose -f docker-compose.prod.yml up -d
```
- [ ] SSH access verified
- [ ] Repository cloned
- [ ] Docker Compose stack started
- [ ] All containers running: `docker compose ps`

### Phase 5: Validation
- [ ] Access Grafana: `http://EC2_IP` (admin/admin)
- [ ] Verify Prometheus datasource connected
- [ ] Verify Loki datasource connected
- [ ] Verify Jaeger datasource connected
- [ ] Check Prometheus targets: `http://EC2_IP:9091/targets` (if exposed)
- [ ] Query logs in Grafana: `{job="ecs-cloudwatch"}`
- [ ] Query metrics in Grafana: `up{job="ecs-services"}`
- [ ] Send test alert to verify Alertmanager

### Phase 6: Configure Applications
- [ ] Update ECS task definitions with metrics ports
- [ ] Deploy instrumented applications
- [ ] Verify applications appear in Prometheus targets
- [ ] Verify logs appear in Loki
- [ ] Verify traces appear in Jaeger
- [ ] Create Grafana dashboards for your services

## Security Checklist

- [ ] Change Grafana admin password
- [ ] Restrict `allowed_cidrs` to your IP only (not 0.0.0.0/0)
- [ ] Use IAM roles instead of access keys
- [ ] Enable encryption for S3 bucket
 - [ ] Use HTTPS for Grafana (add ALB or reverse proxy via ACM)
- [ ] Rotate secrets regularly
- [ ] Enable CloudTrail logging
- [ ] Set up AWS Config rules
- [ ] Configure backup for Grafana dashboards

## Cost Optimization Checklist

- [ ] Use t3a/t4g instances instead of t3 (10-20% cheaper)
- [ ] Consider spot instances for non-critical workloads
- [ ] Set Prometheus retention to 15-30 days (not unlimited)
- [ ] Set Loki retention to 30-90 days
- [ ] Increase scrape intervals to 30-60s
- [ ] Use S3 lifecycle policies to delete old logs
- [ ] Monitor costs with AWS Cost Explorer
- [ ] Set up billing alerts
- [ ] Review and remove unused resources monthly

## Monitoring Checklist

- [ ] Create dashboards for ECS cluster overview
- [ ] Create dashboards for each service
- [ ] Set up alerts for:
  - [ ] High CPU usage
  - [ ] High memory usage
  - [ ] Service down
  - [ ] High error rate (5xx)
  - [ ] Disk space low
- [ ] Configure alert routing (Slack/email/PagerDuty)
- [ ] Test alert notifications
- [ ] Document runbooks for common issues

## Troubleshooting Checklist

If something doesn't work:

### Prometheus can't discover ECS services
- [ ] Check IAM permissions for EC2/ECS describe actions
- [ ] Verify region and cluster name in prometheus.yml
- [ ] Check security groups allow traffic from Prometheus to ECS tasks
- [ ] Verify ECS tasks have correct port mappings

### Loki can't write to S3
- [ ] Check IAM permissions for S3 PutObject
- [ ] Verify S3 bucket name and region in loki-config.yml
- [ ] Check S3 bucket policy allows access from Loki
- [ ] Check CloudWatch logs for Loki container errors

### Promtail can't read CloudWatch
- [ ] Check IAM permissions for CloudWatch Logs read actions
- [ ] Verify log group names in promtail-config.yml
- [ ] Check log stream prefixes match your services
- [ ] Verify region matches your ECS region

### Grafana can't connect to datasources
- [ ] Check datasource URLs are correct
- [ ] Verify services are running: `docker compose ps`
- [ ] Check security groups allow traffic between services
- [ ] Test connectivity: `curl http://prometheus:9090/-/healthy`

## Rollback Plan

If you need to rollback:

1. Stop the monitoring stack:
   ```bash
   docker compose -f docker-compose.prod.yml down
   ```

2. Destroy infrastructure:
   ```bash
   cd terraform/
   terraform destroy
   ```

3. Restore configs from backup:
   ```bash
   cp backup/*.bak original-location/
   ```

## Next Steps After Migration

- [ ] Set up regular backups
- [ ] Document custom dashboards
- [ ] Train team on using Grafana/Prometheus
- [ ] Set up Rundeck for operational automation
- [ ] Create SLO/SLI dashboards
- [ ] Implement distributed tracing for all services
- [ ] Set up synthetic monitoring
- [ ] Configure cost monitoring dashboards
