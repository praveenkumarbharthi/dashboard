# ECS Observability & Management Platform

## 🎯 Project Overview

### What is this project?
This is a comprehensive observability and infrastructure management platform designed for AWS ECS environments. It combines infrastructure automation, monitoring, logging, distributed tracing, and operational management into a unified stack.

### ⚡ Quick Start - New to this project?

**For Production AWS Deployment**: Start here! 👇
1. **Read**: [MIGRATION-SUMMARY.md](MIGRATION-SUMMARY.md) - Overview of production setup
2. **Follow**: [MIGRATION-GUIDE.md](MIGRATION-GUIDE.md) - Detailed step-by-step instructions
3. **Check**: [DEPLOYMENT-CHECKLIST.md](DEPLOYMENT-CHECKLIST.md) - Don't miss any steps
4. **Run**: `bash scripts/validate-aws-setup.sh` - Validate your AWS environment
5. **Deploy**: `bash scripts/deploy-to-aws.sh` - Automated deployment wizard

**For Local Development**: Continue reading below for docker-compose setup.

### What problem does it solve?
- **Infrastructure Automation**: Terraform templates for consistent ECS deployments
- **Complete Observability**: Metrics (Prometheus), Logs (Loki), Traces (Jaeger)
- **Operational Management**: Rundeck for ECS task management and automation
- **Developer Experience**: Backstage developer portal for service discovery
- **CI/CD Integration**: GitLab pipelines for automated deployments

### How do all components connect?
```
┌─────────────┐    ┌──────────────┐    ┌─────────────┐
│   Backstage │────│   Grafana    │────│  Rundeck    │
│  (Portal)   │    │ (Dashboards) │    │ (Actions)   │
└─────────────┘    └──────────────┘    └─────────────┘
       │                    │                    │
       │            ┌───────┴───────┐           │
       │            │               │           │
       ▼            ▼               ▼           ▼
┌─────────────┐ ┌──────────┐ ┌──────────┐ ┌─────────────┐
│ Sample Apps │ │Prometheus│ │   Loki   │ │    ECS      │
│  (Traced)   │ │(Metrics) │ │ (Logs)   │ │ (Workloads) │
└─────────────┘ └──────────┘ └──────────┘ └─────────────┘
       │            │           │           │
       └────────────┼───────────┼───────────┘
                    │           │
                ┌───▼───────────▼───┐
                │     Jaeger        │
                │   (Tracing)       │
                └───────────────────┘
```

---

## 📚 Table of Contents
- [📁 Components](#-components)
- [🚀 Getting Started (Local)](#-getting-started-local)
- [☁️ Production Deployment (AWS)](#️-production-deployment-aws)
  - [Non-local deployment with GitLab → EC2](#non-local-deployment-with-gitlab--ec2)
- [📊 Observability Details](#-observability-details)
- [🛠️ Operations & Workflows](#-operations--workflows)
- [✅ Best Practices & Cost Optimization](#-best-practices--cost-optimization)
- [🧯 Disaster Recovery](#-disaster-recovery)
- [🆘 Support & Troubleshooting](#-support--troubleshooting)
- [✅ Quick Start Checklist](#-quick-start-checklist)

---

## 📁 Components

Below is a breakdown of the folders and how they fit together.

## 📁 Component Deep Dive

### Q: What's in the `terraform/` folder?
**A:** Infrastructure as Code templates for AWS ECS deployment
- `main.tf`: Core ECS cluster, services, and networking configuration
- `variables.tf`: Configurable parameters (cluster name, instance types, etc.)
- **Purpose**: Automated provisioning of ECS infrastructure
- **Connects to**: All monitoring services deploy to this infrastructure

### Q: What's in the `grafana/` folder?
**A:** Grafana configuration and dashboards
- `grafana.ini`: Grafana server configuration
- `provisioning/datasources/`: Auto-configured connections to Prometheus, Loki, Jaeger
- `provisioning/dashboards/`: Pre-built ECS monitoring dashboards
- **Purpose**: Unified visualization layer for all observability data
- **Connects to**: Pulls metrics from Prometheus, logs from Loki, traces from Jaeger

### Q: What's in the `prometheus/` folder?
**A:** Metrics collection configuration
- `prometheus.yml`: Scraping targets and rules
- **Purpose**: Collects metrics from ECS services, cAdvisor, and custom applications
- **Connects to**: Scraped by Grafana, alerts can trigger Rundeck jobs

### Q: What's in the `loki/` and `promtail/` folders?
**A:** Log aggregation system
- `loki-config.yml`: Log storage and indexing configuration
- `promtail-config.yml`: Log collection and forwarding rules
- **Purpose**: Centralized logging for all ECS services and infrastructure
- **Connects to**: Logs displayed in Grafana, can trigger alerts

### Q: What's in the `rundeck/` folder?
**A:** Operational automation platform
- `etc/`: Rundeck server configuration
- `plugins/`: Custom plugins for AWS ECS integration
- `projects/ecs-management/`: Job definitions for ECS operations
- **Purpose**: Automated ECS task management (deploy, scale, restart)
- **Connects to**: Triggered by alerts or manual operations

### Q: What's in the `sample-app/` folder?
**A:** Example microservice with full observability
- `app.py`: Python web service with OpenTelemetry tracing
- `Dockerfile`: Container configuration
- `requirements.txt`: Dependencies including OpenTelemetry
- **Purpose**: Demonstrates proper instrumentation patterns
- **Connects to**: Sends metrics to Prometheus, logs to Loki, traces to Jaeger

### Q: What's in the `backstage-config/` folder?
**A:** Developer portal configuration
- `app-config.yaml`: Backstage configuration for service catalog
- **Purpose**: Service discovery and developer self-service
- **Connects to**: Integrates with all monitoring tools for service health

---

## 🔧 Key Files Explained

### Q: What does `.gitlab-ci.yml` do?
**A:** Defines the CI/CD pipeline with these stages:
1. **Infrastructure**: `terraform plan` and `terraform apply`
2. **Build**: Docker image building and registry push
3. **Deploy**: ECS service updates
4. **Monitor**: Health checks and monitoring setup
5. **Test**: Integration tests against deployed services

### Q: What does `docker-compose.yml` do?
**A:** Local development environment with these services:
- **sample-app**: Example application (port 5001)
- **prometheus**: Metrics collection (port 9091)
- **grafana**: Dashboards (port 3002)
- **loki**: Log aggregation (port 3101)
- **promtail**: Log collection agent
- **jaeger**: Distributed tracing (port 16687)
- **cadvisor**: Container metrics (port 8081)

**Service Communication:**
```
sample-app → prometheus (metrics)
sample-app → loki (logs via promtail)
sample-app → jaeger (traces)
grafana → prometheus, loki, jaeger (visualization)
```

### Q: Where do I see local Docker graphs quickly?
**A:** A prebuilt Grafana dashboard named "Local Docker (cAdvisor)" is provisioned for local runs.
- Direct URL: `http://localhost:3002/d/local-docker/local-docker-cadvisor`
- This dashboard is set as the Grafana home page for convenience. If you prefer another home page, update `grafana/grafana.ini` (`[users] home_page`).

---

---

## 🚀 Getting Started (Local)

### Q: What are the prerequisites?
**A:** Required tools:
- Docker & Docker Compose
- Terraform (>= 1.0)
- AWS CLI configured
- GitLab Runner (for CI/CD)
- kubectl (for ECS Anywhere)

### Q: How to run locally?
**A:** Local development setup:

Option A (recommended): helper script
```bash
./scripts/run-stack.sh
```

Option B: manual commands
```bash
# 1. Start the observability stack
docker compose up -d

# 2. Access services:
# - Grafana: http://localhost:3002 (admin/admin)
# - Prometheus: http://localhost:9091
# - Jaeger: http://localhost:16687
# - Sample App: http://localhost:5001

# Quick link to local Docker dashboard (cAdvisor):
# - http://localhost:3002/d/local-docker/local-docker-cadvisor

# 3. Generate sample data
for i in {1..20}; do curl http://localhost:5001/api/data; sleep 1; done
```

Alerts (local):
- Alertmanager UI: http://localhost:9093
- Example rules loaded from `prometheus/alerts.yml`

---

## ☁️ Production Deployment (AWS)

### Q: How to deploy to AWS?
**A:** Production deployment:
```bash
# 1. Configure AWS credentials
aws configure

# 2. Initialize Terraform
cd terraform/
terraform init

# 3. Plan and apply infrastructure
terraform plan
terraform apply

# 4. Deploy monitoring stack to ECS
# (Automated via GitLab CI or manual ECS deployment)
```

For a comprehensive, from-scratch ECS guide, see `docs/ecs-guide.md`.

### Non-local deployment with GitLab → EC2
**A:** Non-local, GitLab + AWS path:

1) Provision an EC2 host for dashboards (Terraform)
```bash
cd terraform/
terraform init
terraform apply \
  -var="aws_region=<region>" \
  -var="cluster_name=<cluster>" \
  -var="vpc_id=<vpc-xxxx>" \
  -var='subnet_ids=["subnet-aaa","subnet-bbb"]' \
  -var="host_subnet_id=<subnet-for-ec2>" \
  -var="ssh_key_name=<ec2-keypair>" \
  -var='allowed_cidrs=["<your-office-cidr>"]' \
  -var='allowed_ssh_cidrs=["<your-office-cidr>"]'
```

2) Configure GitLab CI/CD variables (in project settings):
- `EC2_HOST`: public IP/DNS of the EC2 host
- `EC2_USER`: e.g., `ec2-user`
- `EC2_SSH_KEY`: private key (protected variable)
- `REPO_DIR`: `/opt/observability` (optional)

3) Push to GitLab: pipeline will rsync files and run `docker-compose.prod.yml` on EC2.

Notes:
- Old local flow remains (see local section). We added a production compose file `docker-compose.prod.yml` to avoid local runs.
- You can restrict Grafana exposure by setting `allowed_cidrs` or by placing an ALB/HTTPS in front later.

### Q: How does the monitoring stack connect?
**A:** Data flow:
1. **Metrics**: ECS services → Prometheus → Grafana
2. **Logs**: ECS services → CloudWatch → Loki → Grafana
3. **Traces**: Applications → Jaeger → Grafana
4. **Alerts**: Prometheus → AlertManager → Rundeck/Slack

---

---

## 🛠️ Operations & Workflows

### Q: What happens when I run `docker-compose up`?
**A:** Local environment startup:
1. Creates Docker network for service communication
2. Starts Prometheus (begins scraping metrics)
3. Starts Loki and Promtail (log collection)
4. Starts Jaeger (trace collection)
5. Starts Grafana (connects to all data sources)
6. Starts sample-app (begins generating telemetry)
7. Starts cAdvisor (container metrics)

### Q: What happens when I run Terraform?
**A:** Infrastructure provisioning:
1. Creates VPC and networking components
2. Provisions ECS cluster with auto-scaling
3. Sets up load balancers and security groups
4. Creates IAM roles for ECS tasks
5. Configures CloudWatch log groups
6. Sets up ECS services for monitoring stack

### Q: How does GitLab CI work?
**A:** Pipeline execution:
1. **Validate**: Terraform syntax and Docker builds
2. **Plan**: Infrastructure changes preview
3. **Apply**: Infrastructure deployment (manual approval)
4. **Build**: Application Docker images
5. **Deploy**: ECS service updates
6. **Monitor**: Health checks and rollback if needed

### Q: What role does Rundeck play?
**A:** Operational automation:
- **ECS Management**: Deploy, scale, restart services
- **Incident Response**: Automated remediation workflows
- **Maintenance**: Scheduled tasks and deployments
- **Self-Service**: Developer access to common operations

### Q: What's a complete pipeline run?
**A:** Full deployment flow:
1. Developer pushes code
2. GitLab CI builds and tests
3. Terraform updates infrastructure
4. ECS deploys new service version
5. Monitoring validates deployment health
6. Alerts trigger if issues detected
7. Rundeck can auto-remediate or rollback

### Q: How to update configurations?
**A:** Configuration management:
- **Prometheus**: Edit `prometheus/prometheus.yml` → redeploy
- **Grafana**: Update `grafana/provisioning/` → restart service
- **Loki**: Modify `loki/loki-config.yml` → rolling update
- **Applications**: Update code → CI/CD pipeline → ECS deployment

---

## 📊 Observability Details

### Q: How does Prometheus collect metrics?
**A:** Metric collection strategy:
- **ECS Services**: Service discovery via ECS API
- **Infrastructure**: cAdvisor for container metrics
- **Applications**: `/metrics` endpoints (OpenTelemetry)
- **Custom Metrics**: Business KPIs via application instrumentation

### Q: How does Loki handle logs?
**A:** Log aggregation flow:
1. **Collection**: Promtail agents on ECS instances
2. **Processing**: Log parsing and labeling
3. **Storage**: Loki with S3 backend (production)
4. **Querying**: LogQL queries in Grafana

### Q: How is Grafana configured?
**A:** Dashboard setup:
- **Data Sources**: Auto-provisioned connections
- **Dashboards**: ECS cluster, service, and application views
- **Local Dev Dashboard**: "Local Docker (cAdvisor)" for immediate graphs from cAdvisor metrics
- **Alerts**: Integrated with Prometheus AlertManager
- **Users**: LDAP/OAuth integration for team access

### Q: How are alerts managed?
**A:** Alerting workflow:
1. **Prometheus**: Defines alert rules
2. **AlertManager**: Routes and groups alerts
3. **Notifications**: Slack, email, PagerDuty
4. **Automation**: Triggers Rundeck remediation jobs

---

## 🔧 Automation & Operations
<!-- Consolidated into 🛠️ Operations & Workflows above -->
---

---

## ✅ Best Practices & Cost Optimization

### Cost Optimization (keep it low/free)
- Prefer a single small EC2 host (Graviton) running Docker with `docker-compose.prod.yml`.
- Use short retention for Prometheus and Loki; avoid S3/Dynamo until needed.
- Increase Prometheus scrape interval to 30–60s for non-critical services.
- Restrict public access (CIDRs) and use SSM Session Manager or SSH tunneling.
- Avoid ALBs unless required; expose only Grafana (port 80/443).
- Consider EC2 launch type for always-on monitoring (cheaper than Fargate at steady state).

### Security Best Practices
- Use IAM roles for EC2/ECS tasks; avoid long-lived keys.
- Store secrets in AWS Secrets Manager/SSM Parameter Store.
- Enforce TLS for public endpoints via ALB or reverse proxy.
- Lock down SG ingress to office/VPN CIDRs.

---

## 💰 Cost Overview (Free vs Paid)

### Free/open-source software (you only pay infra if hosted)
| Category | Option | License |
|---|---|---|
| Dashboards | Grafana OSS (self-hosted) | AGPLv3 |
| Metrics | Prometheus | Apache-2.0 |
| Logs | Loki | AGPLv3 |
| Log agent | Promtail | Apache-2.0 |
| Tracing | Jaeger | Apache-2.0 |
| Tracing (alt) | Tempo | AGPLv3 |
| Alerting | Alertmanager | Apache-2.0 |
| Portal | Backstage | Apache-2.0 |
| Runbooks | Rundeck Community | Apache-2.0 |
| IaC | Terraform CLI | BUSL |
| Containers | Docker Engine (Linux) | Apache-2.0 |

### Managed/paid options (approximate guidance)
| Category | Option | Free tier | Cost notes |
|---|---|---|---|
| Dashboards | Grafana Cloud | Limited | Paid by users/data/retention |
| Metrics | Amazon Managed Prometheus (AMP) | No | Per sample ingested/storage |
| Logs | Grafana Cloud Loki | Limited | Per GB ingested and retention |
| Tracing | AWS X-Ray | No | Per trace and storage |
| Containers | Docker Desktop (Mac/Win) | Limited | Pro/Team plans are paid |
| CI/CD | GitLab (Pro) | N/A | You already have Pro plan |

### AWS infrastructure costs (if hosting in AWS)
| Resource | Typical usage | Cost notes |
|---|---|---|
| EC2 | Single small host (Grafana/Prom/Loki) | ~ $8–$25/mo (size/region/spot) |
| EBS | Disk for Prometheus/Loki | Per GB-month (small = cheap) |
| S3 | Loki object store (optional) | Per GB-month + requests |
| ECS Fargate | Always-on tasks | Per vCPU/GB-hour (adds up) |
| CloudWatch Logs | App logs | Per ingested GB + retention |
| ALB/NLB | Public access | Hourly + LCU (avoid unless needed) |

Notes
- “Free” means the software license is free; running it in AWS still incurs infra charges.
- Lowest ongoing cost: one small EC2 instance, short retention, no ALB; expose only Grafana.

### Q: What security improvements can be made?
**A:** Security enhancements:
- **Secrets Management**: AWS Secrets Manager integration
- **Network Security**: VPC endpoints, private subnets
- **Access Control**: IAM roles, Grafana RBAC
- **Encryption**: TLS everywhere, encrypted storage

### Q: What monitoring enhancements are possible?
**A:** Advanced observability:
- **SLI/SLO Dashboards**: Service level monitoring
- **Distributed Tracing**: Cross-service request flows
- **Synthetic Monitoring**: Proactive health checks
- **Cost Monitoring**: Resource usage and optimization

### Q: How to improve Terraform modularity?
**A:** Infrastructure improvements:
- **Modules**: Reusable ECS, networking, monitoring modules
- **Environments**: Dev/staging/prod configurations
- **State Management**: Remote state with locking
- **Policy as Code**: Terraform Sentinel policies

### Q: What documentation is missing?
**A:** Documentation gaps:
- **Runbooks**: Incident response procedures
- **Architecture Diagrams**: Service dependencies
- **Troubleshooting Guides**: Common issues and solutions
- **Onboarding**: New developer setup guide

---

---

## 🧯 Disaster Recovery

### Q: How to rebuild everything from scratch?
**A:** Complete recovery procedure:

**Step 1: Infrastructure**
```bash
cd terraform/
terraform init
terraform apply
```

**Step 2: Monitoring Stack**
```bash
# Deploy via ECS or local development
docker-compose up -d
```

**Step 3: Applications**
```bash
# Trigger CI/CD pipeline or manual deployment
git push origin main
```

**Step 4: Validation**
```bash
# Check all services are healthy
curl http://grafana-url/api/health
curl http://prometheus-url/-/healthy
curl http://jaeger-url/api/services
```

### Q: What's the exact recovery sequence?
**A:** Recovery order (dependencies matter):
1. **AWS Infrastructure** (VPC, ECS cluster)
2. **Core Services** (Prometheus, Loki, Jaeger)
3. **Visualization** (Grafana with data sources)
4. **Applications** (Sample apps and business services)
5. **Automation** (Rundeck jobs and GitLab runners)
6. **Validation** (End-to-end testing)

---

---

## ✅ Quick Start Checklist

- [ ] Clone repository
- [ ] Install prerequisites (Docker, Terraform, AWS CLI)
- [ ] Configure AWS credentials
- [ ] Run `docker-compose up -d` for local development
- [ ] Access Grafana at http://localhost:3002
- [ ] Generate sample data: `curl http://localhost:5001/api/data`
- [ ] View metrics, logs, and traces in Grafana
- [ ] Deploy to AWS with `terraform apply`
- [ ] Configure GitLab CI/CD pipeline
- [ ] Set up Rundeck automation jobs

---

---

## 🆘 Support & Troubleshooting

### Common Issues:
- **Port Conflicts**: Check if ports 3002, 9091, 16687 are available
- **Docker Issues**: Ensure Docker daemon is running
- **AWS Permissions**: Verify ECS and CloudWatch permissions
- **Memory Issues**: Increase Docker memory allocation

### Useful Commands:
```bash
# Check service health
docker-compose ps
docker logs <service-name>

# Terraform debugging
terraform plan -detailed-exitcode
terraform show

# ECS debugging
aws ecs describe-services --cluster <cluster-name>
aws logs describe-log-groups
```

For additional support, check the GitLab issues or contact the platform team.