# Migration Guide: Local/Dummy to AWS Production

## Overview
This guide walks you through migrating from the local Docker development setup with dummy data to a production AWS deployment with real ECS services, metrics, logs, and traces.

## Table of Contents
1. [Prerequisites](#prerequisites)
2. [Architecture Decision](#architecture-decision)
3. [Step-by-Step Migration](#step-by-step-migration)
4. [Validation & Testing](#validation--testing)
5. [Rollback Plan](#rollback-plan)

---

## Prerequisites

### AWS Requirements
- [ ] AWS Account with admin access
- [ ] AWS CLI configured: `aws configure`
- [ ] AWS region selected (e.g., `us-east-1` or `ap-south-1`)
- [ ] VPC with at least 2 subnets (public and private recommended)
- [ ] EC2 key pair created for SSH access
- [ ] S3 bucket for Loki storage (e.g., `your-company-loki-storage`)
- [ ] ECR repository for your application images

### Local Tools
- [ ] Terraform >= 1.0
- [ ] Docker & Docker Compose
- [ ] kubectl (if using ECS Anywhere)
- [ ] jq (for JSON parsing)

### Information to Gather
```bash
# Run these commands and save the output:
aws ec2 describe-vpcs --query 'Vpcs[*].[VpcId,Tags[?Key==`Name`].Value|[0]]' --output table
aws ec2 describe-subnets --query 'Subnets[*].[SubnetId,VpcId,AvailabilityZone,Tags[?Key==`Name`].Value|[0]]' --output table
aws ec2 describe-key-pairs --query 'KeyPairs[*].KeyName' --output table
```

Save these values:
- **VPC ID**: `vpc-xxxxxxxxx`
- **Subnet IDs**: `["subnet-aaa", "subnet-bbb"]`
- **SSH Key Name**: `your-key-name`
- **AWS Region**: `us-east-1`
- **S3 Bucket for Loki**: `your-loki-bucket`
- **Your Office/Home IP CIDR**: `x.x.x.x/32` (for security group)

---

## Architecture Decision

### Option A: Single EC2 Host (Cost-Effective, Recommended for Start)
**Best for**: Small teams, development, staging, low traffic

```
┌─────────────────────────────────────────┐
│         Single EC2 Instance             │
│  (t3.medium or t3a.medium Graviton)     │
│                                         │
│  ┌─────────────────────────────────┐   │
│  │  Docker Compose Stack:          │   │
│  │  - Grafana (port 80)            │   │
│  │  - Prometheus                    │   │
│  │  - Loki (S3 backend)            │   │
│  │  - Promtail                     │   │
│  │  - Jaeger                       │   │
│  │  - Alertmanager                 │   │
│  └─────────────────────────────────┘   │
└─────────────────────────────────────────┘
              │
              │ Monitors
              ▼
┌─────────────────────────────────────────┐
│           ECS Cluster                   │
│  ┌──────────┐  ┌──────────┐            │
│  │ Service1 │  │ Service2 │  ...       │
│  └──────────┘  └──────────┘            │
└─────────────────────────────────────────┘
```

**Pros**: 
- $15-30/month total cost
- Simple to manage
- Quick to deploy
- Easy troubleshooting

**Cons**:
- Single point of failure
- Limited scalability
- Manual maintenance

### Option B: Full ECS Deployment (Production-Grade)
**Best for**: Production, high availability, compliance requirements

```
┌────────────────────────────────────────────────┐
│              ECS Cluster                       │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐    │
│  │ Grafana  │  │Prometheus│  │   Loki   │    │
│  │  (ECS)   │  │  (ECS)   │  │  (ECS)   │    │
│  └──────────┘  └──────────┘  └──────────┘    │
│       │             │              │          │
│       └─────────────┴──────────────┘          │
│                     │                         │
│                     ▼                         │
│            ┌──────────────┐                   │
│            │  App Services│                   │
│            └──────────────┘                   │
└────────────────────────────────────────────────┘
           │                  │
           ▼                  ▼
    ┌──────────┐      ┌──────────┐
    │    ALB   │      │    S3    │
    │          │      │  (Loki)  │
    └──────────┘      └──────────┘
```

**Pros**:
- High availability
- Auto-scaling
- AWS managed

**Cons**:
- Higher cost ($100-300/month)
- More complex
- Requires Fargate or EC2 launch type management

---

## Step-by-Step Migration

### Phase 1: Prepare AWS Infrastructure

#### Step 1.1: Create S3 Bucket for Loki
```bash
# Create bucket
export LOKI_BUCKET="your-company-loki-storage-$(date +%s)"
export AWS_REGION="us-east-1"

aws s3 mb s3://${LOKI_BUCKET} --region ${AWS_REGION}

# Enable versioning (optional but recommended)
aws s3api put-bucket-versioning \
  --bucket ${LOKI_BUCKET} \
  --versioning-configuration Status=Enabled

# Set lifecycle policy for cost optimization
cat > loki-lifecycle.json << 'EOF'
{
  "Rules": [
    {
      "Id": "DeleteOldLogs",
      "Status": "Enabled",
      "Prefix": "",
      "Expiration": {
        "Days": 30
      }
    }
  ]
}
EOF

aws s3api put-bucket-lifecycle-configuration \
  --bucket ${LOKI_BUCKET} \
  --lifecycle-configuration file://loki-lifecycle.json
```

#### Step 1.2: Create Terraform Variables File
```bash
# Save VPC and subnet info
cat > terraform/terraform.tfvars << 'EOF'
# AWS Configuration
aws_region = "us-east-1"  # Change to your region

# ECS Configuration
cluster_name = "production-ecs-cluster"

# Network Configuration (REQUIRED - Replace with your values)
vpc_id      = "vpc-xxxxxxxxx"  # Your VPC ID
subnet_ids  = ["subnet-aaa", "subnet-bbb"]  # Your subnet IDs

# Observability Host Configuration
host_subnet_id     = "subnet-aaa"  # Public subnet for EC2 host
host_instance_type = "t3a.medium"  # Or t3.medium
ssh_key_name       = "your-ec2-key-name"  # Your EC2 key pair

# Security Configuration
allowed_cidrs     = ["1.2.3.4/32"]  # Your office/home IP for Grafana access
allowed_ssh_cidrs = ["1.2.3.4/32"]  # Your office/home IP for SSH access

# Loki S3 Configuration (you'll use this in loki config)
# loki_s3_bucket = "your-loki-bucket"  # Uncomment after creating bucket
EOF

echo "✅ Created terraform/terraform.tfvars - EDIT THIS FILE WITH YOUR VALUES!"
```

#### Step 1.3: Deploy Infrastructure
```bash
cd terraform/

# Initialize Terraform
terraform init

# Validate configuration
terraform validate

# Review the plan
terraform plan

# Apply (creates ECS cluster + EC2 host for monitoring)
terraform apply -auto-approve

# Save outputs
terraform output > ../terraform-outputs.txt
```

---

### Phase 2: Remove Dummy Data & Configure Real Services

#### Step 2.1: Update Sample Application for Production
The current `sample-app/app.py` has hardcoded delays and fake data. We'll update it to be a real application template.

**Changes needed**:
- Remove random sleep delays
- Remove fake database/API simulation
- Keep OpenTelemetry instrumentation
- Add real application logic placeholder

#### Step 2.2: Configure Prometheus for ECS Service Discovery

Update `prometheus/prometheus.yml`:
- Remove `cadvisor` job (Docker-specific)
- Enable ECS service discovery
- Configure proper relabeling
- Set scrape intervals for cost optimization

#### Step 2.3: Configure Loki for S3 Storage

Update `loki/loki-config.yml`:
- Switch from filesystem to S3
- Configure boltdb-shipper
- Set up compactor
- Configure retention policies

#### Step 2.4: Configure Promtail for CloudWatch

Update `promtail/promtail-config.yml`:
- Add CloudWatch scraper config
- Configure log group targets
- Set up proper labeling

#### Step 2.5: Configure Alertmanager for Real Notifications

Update `alertmanager/alertmanager.yml`:
- Add Slack webhook
- Add email notifications
- Configure routing rules
- Set up inhibition rules

---

### Phase 3: Deploy Monitoring Stack

#### Option A: Deploy to EC2 Host (Recommended for Start)

```bash
# Get EC2 host IP from Terraform output
export EC2_HOST=$(terraform output -raw observability_host_public_ip)
export EC2_USER="ec2-user"

# Copy SSH key and set permissions
chmod 600 ~/.ssh/your-key.pem

# SSH to the host
ssh -i ~/.ssh/your-key.pem ${EC2_USER}@${EC2_HOST}

# On the EC2 host:
cd /opt/observability

# Clone your repository (if not already done by user_data)
git clone https://github.com/your-org/dashboard.git .

# Update configs with production values (see next steps)

# Start the stack
docker compose -f docker-compose.prod.yml up -d

# Check status
docker compose -f docker-compose.prod.yml ps
docker compose -f docker-compose.prod.yml logs -f grafana
```

#### Option B: Deploy to ECS (Advanced)

See `docs/ecs-guide.md` for full ECS deployment of monitoring stack.

---

### Phase 4: Configure Your Applications

#### Step 4.1: Instrument Your Applications

Add to your application:

**For Python/Flask:**
```python
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from prometheus_client import Counter, Histogram, generate_latest

# Prometheus metrics
REQUEST_COUNT = Counter('http_requests_total', 'Total HTTP requests', ['method', 'endpoint', 'status'])
REQUEST_DURATION = Histogram('http_request_duration_seconds', 'HTTP request duration', ['method', 'endpoint'])

# OpenTelemetry tracing
tracer_provider = TracerProvider()
otlp_exporter = OTLPSpanExporter(endpoint="http://jaeger:4317", insecure=True)
tracer_provider.add_span_processor(BatchSpanProcessor(otlp_exporter))
trace.set_tracer_provider(tracer_provider)
```

**For Node.js/Express:**
```javascript
const client = require('prom-client');
const { NodeTracerProvider } = require('@opentelemetry/sdk-trace-node');
const { OTLPTraceExporter } = require('@opentelemetry/exporter-trace-otlp-grpc');

// Prometheus metrics endpoint
app.get('/metrics', (req, res) => {
  res.set('Content-Type', client.register.contentType);
  res.end(client.register.metrics());
});
```

#### Step 4.2: Update ECS Task Definitions

```json
{
  "family": "my-service",
  "containerDefinitions": [
    {
      "name": "app",
      "image": "your-ecr-repo/app:latest",
      "portMappings": [
        {"containerPort": 8080, "protocol": "tcp"},
        {"containerPort": 9090, "protocol": "tcp"}  // Metrics port
      ],
      "environment": [
        {"name": "OTEL_EXPORTER_OTLP_ENDPOINT", "value": "http://jaeger:4317"},
        {"name": "OTEL_SERVICE_NAME", "value": "my-service"}
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/production-ecs-cluster",
          "awslogs-region": "us-east-1",
          "awslogs-stream-prefix": "my-service"
        }
      }
    }
  ]
}
```

---

### Phase 5: Validation

#### Check Prometheus
```bash
# Port forward or access via public IP
curl http://${EC2_HOST}/prometheus/targets

# Should see your ECS services listed
```

#### Check Loki
```bash
# Query logs via Grafana
# Or via CLI:
curl -G http://${EC2_HOST}/loki/api/v1/query \
  --data-urlencode 'query={job="ecs"}' \
  --data-urlencode 'limit=10'
```

#### Check Grafana
```bash
# Access: http://${EC2_HOST}
# Login: admin/admin
# Navigate to Explore
# Select Prometheus datasource
# Query: up{job="ecs-sd"}
```

---

## Configuration Files Summary

| File | Change Required | Purpose |
|------|----------------|---------|
| `prometheus/prometheus.yml` | ✅ UPDATE | ECS service discovery |
| `loki/loki-config.yml` | ✅ UPDATE | S3 backend config |
| `promtail/promtail-config.yml` | ✅ UPDATE | CloudWatch integration |
| `alertmanager/alertmanager.yml` | ✅ UPDATE | Real notification channels |
| `grafana/provisioning/datasources/datasources.yml` | ⚠️ MAYBE | If using external endpoints |
| `terraform/terraform.tfvars` | ✅ CREATE | AWS infrastructure values |
| `sample-app/app.py` | ✅ UPDATE | Remove dummy data |
| `docker-compose.prod.yml` | ℹ️ READY | Already production-ready |

---

## Cost Estimation

### Option A: Single EC2 Host
- EC2 t3a.medium: ~$25/month (or t3.small ~$15/month)
- EBS 30GB: ~$3/month
- S3 storage (100GB): ~$2-3/month
- CloudWatch Logs (5GB): ~$2.50/month
- Data transfer: ~$5-10/month
- **Total: ~$35-45/month**

### Option B: Full ECS Deployment
- ECS Fargate tasks (4 tasks, 0.5 vCPU each): ~$90/month
- ALB: ~$20/month
- S3/CloudWatch: ~$10/month
- Data transfer: ~$20/month
- **Total: ~$140-160/month**

---

## Rollback Plan

If something goes wrong:

1. **Keep local Docker setup running** - Don't remove local configs until production is validated
2. **Terraform destroy** - If infrastructure issues: `terraform destroy`
3. **Backup configs** - Keep a copy of working configs in `backup/` folder
4. **Git branches** - Work on a `production-migration` branch, don't commit to main until validated

---

## Next Steps

After reading this guide, proceed with the actual configuration file updates using the provided templates and scripts.

**Ready to start?** Begin with Phase 1, Step 1.1!
