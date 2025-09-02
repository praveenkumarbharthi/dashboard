# ECS Observability Stack: From-Scratch Development & Deployment Guide

This guide explains how to adapt and deploy this repository for a real AWS ECS environment (Fargate or EC2), including metrics, logs, traces, dashboards, and operational automation.

## 1) Prerequisites

- AWS account and Admin access to create IAM roles, ECS, VPC, and S3
- AWS CLI configured: `aws configure`
- Terraform >= 1.0 installed
- Docker & Docker Compose for local testing
- Optionally: a container registry (ECR)

## 2) Architecture Choices

- Metrics: Prometheus scraping your ECS services' `/metrics` endpoints
- Logs: Loki with either Promtail CloudWatch target or FireLens/Fluent Bit → CloudWatch → Loki
- Traces: Jaeger (or Tempo/X-Ray) via OTLP
- Dashboards: Grafana pre-provisioned with Prometheus/Loki/Jaeger
- Ops: Rundeck jobs to manage ECS services

Decide:
- Where will Prometheus, Loki, Grafana, and Jaeger run? (Local, ECS, EKS, or managed)
- For production: prefer HA backends (e.g., Loki boltdb-shipper + S3)

## 3) Terraform: Provision Core ECS

Edit `terraform/variables.tf` as needed:
- `aws_region`: Set your region (e.g., `ap-south-1`)
- `cluster_name`: Set your ECS cluster name
- `vpc_id` and `subnet_ids`: Existing networking to place tasks

Review `terraform/main.tf`:
- ECS cluster with Container Insights enabled
- Task execution role and CloudWatch log group
- Sample task definition (replace image with your ECR image)
- ECS service with Fargate and basic networking

Commands:
```bash
cd terraform
terraform init
terraform plan -var="aws_region=<your-region>" -var="cluster_name=<your-cluster>" -var="vpc_id=<vpc-xxxx>" -var='subnet_ids=["subnet-aaa","subnet-bbb"]'
terraform apply -auto-approve ... (same vars as plan)
```

## 4) Application Instrumentation

- Metrics: expose `/metrics` (Prometheus client libs)
- Logs: stdout/stderr or send to CloudWatch via `awslogs` driver
- Traces: OTLP exporter pointing to Jaeger/Tempo/X-Ray

Update your task definitions to include:
- `awslogs` config for logs
- Environment variables for tracing endpoint (e.g., `OTEL_EXPORTER_OTLP_ENDPOINT`)

## 5) Prometheus Configuration

Edit `prometheus/prometheus.yml`:
- Choose discovery:
  - `ec2_sd_configs` with tag relabeling (ECS on EC2)
  - or `ecs_sd_configs` (Prometheus >= 2.43) for task-level discovery
- Set `region`, target `port`, and relabeling to match your metadata

If Prometheus runs outside AWS, ensure network access to your services (via NLB/ALB or private connectivity).

## 6) Loki and Log Ingestion

Edit `loki/loki-config.yml` for production:
- Switch to boltdb-shipper with S3 object store
- Set retention via ruler or compactor (if applicable)

Log collection options:
- Fargate: Use FireLens/Fluent Bit to CloudWatch Logs, then Promtail CloudWatch target pulls into Loki
- EC2: Run Promtail on instances to read `/var/lib/docker/containers/*/*log`

Promtail updates in `promtail/promtail-config.yml`:
- If using CloudWatch target, configure it and point to your log groups
- If pointing to a remote Loki, update the `clients.url`

## 7) Grafana Datasources and Dashboards

Edit `grafana/provisioning/datasources/datasources.yml`:
- Point Prometheus and Loki URLs to wherever they run in production
- Add Tempo or X-Ray if not using Jaeger

Place custom dashboards JSON files in `grafana/provisioning/dashboards/` and use variables for `cluster`, `service`, etc.

## 8) Rundeck ECS Jobs

Review `rundeck/projects/ecs-management/jobs/ecs-actions.yaml`:
- Ensure Rundeck execution node has AWS credentials/role
- Optionally set default `cluster` via project config
- Extend jobs for deployments, rollbacks, and diagnostics

## 9) Deploying the Monitoring Stack

Options:
- Run Prometheus, Loki, Grafana, and Jaeger in ECS as services behind an internal ALB
- Or use managed offerings (Grafana Cloud, AMP for Prometheus)

For ECS deployment, create task definitions and services for each component and supply their configs via EFS, S3, or baked into images.

## 10) Security & Ops

- Use IAM roles for tasks (IRSA-like patterns on ECS)
- Store secrets in AWS Secrets Manager/SSM Parameter Store
- Restrict SG ingress/egress; prefer private subnets + NAT
- Enable TLS for Grafana and Loki endpoints (ALB HTTPS)

## 11) Validation Checklist

- Can Prometheus discover and scrape your services?
- Do logs from services appear in Grafana Explore via Loki?
- Do traces appear in Jaeger/Tempo?
- Are dashboards populated and variables working?
- Can Rundeck list and manage ECS services?

## 12) Local to Cloud Parity

Local: `docker compose up -d` for quick iteration.
Cloud: mirror configs; update endpoints/URLs, and ensure IAM/Networking are correct.

## 13) Troubleshooting

- Prometheus cannot scrape: check SGs, target port, discovery relabeling
- Logs missing: verify CloudWatch group names and Promtail/Loki endpoints
- Traces missing: verify OTLP endpoint and firewall
- Grafana empty: check datasource URLs and permissions
- Rundeck errors: check AWS creds and IAM permissions for ECS

---

Appendix: Example Production Loki Storage (snippet)
```yaml
schema_config:
  configs:
  - from: 2024-01-01
    store: boltdb-shipper
    object_store: s3
    schema: v13
    index:
      prefix: index_
      period: 24h
storage_config:
  s3:
    bucketnames: your-bucket
    region: ap-south-1
    s3forcepathstyle: true
compactor:
  working_directory: /data/compactor
  shared_store: s3
```


