# System Architecture Documentation

## Executive Summary

This document provides comprehensive architectural documentation for the ECS Observability & Management Platform, including system design, data flows, integration points, and scaling considerations.

---

## Table of Contents

1. [High-Level Architecture](#high-level-architecture)
2. [Component Architecture](#component-architecture)
3. [Data Flow Diagrams](#data-flow-diagrams)
4. [Network Architecture](#network-architecture)
5. [Security Architecture](#security-architecture)
6. [Scaling Architecture](#scaling-architecture)
7. [Disaster Recovery Architecture](#disaster-recovery-architecture)

---

## High-Level Architecture

### Production Deployment Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                          AWS Cloud (VPC)                            │
│                                                                     │
│  ┌────────────────────────────────────────────────────────────┐   │
│  │                    Public Subnets                          │   │
│  │                                                            │   │
│  │  ┌──────────────────┐      ┌──────────────────┐          │   │
│  │  │   Internet GW    │      │  NAT Gateway     │          │   │
│  │  └────────┬─────────┘      └────────┬─────────┘          │   │
│  │           │                         │                     │   │
│  │  ┌────────▼──────────────────────────▼─────────────────┐ │   │
│  │  │        Application Load Balancer (ALB)              │ │   │
│  │  │  - HTTPS (443) with ACM certificate                 │ │   │
│  │  │  - WAF integration                                  │ │   │
│  │  │  - Access logs to S3                                │ │   │
│  │  └──────────────────┬──────────────────────────────────┘ │   │
│  └─────────────────────┼────────────────────────────────────┘   │
│                        │                                         │
│  ┌─────────────────────▼────────────────────────────────────┐   │
│  │                 Private Subnets (Multi-AZ)               │   │
│  │                                                          │   │
│  │  ┌────────────────────────────────────────────────┐     │   │
│  │  │         Observability Host (EC2)               │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Grafana (HTTPS via ALB)             │      │     │   │
│  │  │  │  - Dashboards                        │      │     │   │
│  │  │  │  - Alerting                          │      │     │   │
│  │  │  │  - User management                   │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Prometheus                          │      │     │   │
│  │  │  │  - Metrics collection                │      │     │   │
│  │  │  │  - ECS service discovery             │      │     │   │
│  │  │  │  - Alert evaluation                  │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Loki                                │      │     │   │
│  │  │  │  - Log aggregation                   │      │     │   │
│  │  │  │  - S3 backend storage                │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Promtail                            │      │     │   │
│  │  │  │  - CloudWatch log scraping           │      │     │   │
│  │  │  │  - Log forwarding to Loki            │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Jaeger                              │      │     │   │
│  │  │  │  - Distributed tracing               │      │     │   │
│  │  │  │  - Trace storage                     │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  │  ┌──────────────────────────────────────┐      │     │   │
│  │  │  │  Alertmanager                        │      │     │   │
│  │  │  │  - Alert routing                     │      │     │   │
│  │  │  │  - Notification management           │      │     │   │
│  │  │  └──────────────────────────────────────┘      │     │   │
│  │  └────────────────────────────────────────────────┘     │   │
│  │                        │                                 │   │
│  │  ┌─────────────────────▼────────────────────────────┐   │   │
│  │  │         ECS Cluster (Fargate/EC2)                │   │   │
│  │  │                                                  │   │   │
│  │  │  ┌──────────┐  ┌──────────┐  ┌──────────┐      │   │   │
│  │  │  │ Service1 │  │ Service2 │  │ Service3 │      │   │   │
│  │  │  │  Task    │  │  Task    │  │  Task    │      │   │   │
│  │  │  │          │  │          │  │          │      │   │   │
│  │  │  │ /metrics │  │ /metrics │  │ /metrics │      │   │   │
│  │  │  │ OTLP     │  │ OTLP     │  │ OTLP     │      │   │   │
│  │  │  │ awslogs  │  │ awslogs  │  │ awslogs  │      │   │   │
│  │  │  └──────────┘  └──────────┘  └──────────┘      │   │   │
│  │  └──────────────────────────────────────────────────┘   │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                                                  │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │              VPC Endpoints (PrivateLink)                 │   │
│  │  - S3 Endpoint                                           │   │
│  │  - CloudWatch Logs Endpoint                              │   │
│  │  - ECR Endpoint                                          │   │
│  │  - Secrets Manager Endpoint                              │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                                                  │
└──────────────────────┬───────────────────┬───────────────────────┘
                       │                   │
                       ▼                   ▼
         ┌─────────────────────┐  ┌───────────────────┐
         │   S3 Buckets        │  │  Secrets Manager  │
         │  - Loki logs        │  │  - API keys       │
         │  - Backups          │  │  - Passwords      │
         │  - ALB logs         │  │  - Tokens         │
         └─────────────────────┘  └───────────────────┘
```

---

## Component Architecture

### 1. Metrics Pipeline (Prometheus)

```
┌─────────────────────────────────────────────────────────┐
│                  Prometheus Architecture                │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │           Service Discovery                  │      │
│  │  ┌────────────┐  ┌────────────┐             │      │
│  │  │ ECS SD     │  │ EC2 SD     │             │      │
│  │  └─────┬──────┘  └─────┬──────┘             │      │
│  └────────┼───────────────┼──────────────────────┘      │
│           │               │                             │
│           ▼               ▼                             │
│  ┌──────────────────────────────────────────────┐      │
│  │           Scrape Engine                      │      │
│  │  - Metrics collection (30s interval)         │      │
│  │  - Target health checking                    │      │
│  │  - Metadata enrichment                       │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           TSDB Storage                       │      │
│  │  - Time series database                      │      │
│  │  - 15-day retention                          │      │
│  │  - Compression enabled                       │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Query Engine                       │      │
│  │  - PromQL execution                          │      │
│  │  - Query optimization                        │      │
│  │  - Result caching                            │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ├───────────┐                           │
│                 ▼           ▼                           │
│  ┌──────────────────┐  ┌──────────────────┐           │
│  │  Alert Manager   │  │    Grafana       │           │
│  │  - Rule eval     │  │    - Dashboards  │           │
│  └──────────────────┘  └──────────────────┘           │
└─────────────────────────────────────────────────────────┘
```

### 2. Logging Pipeline (Loki + Promtail)

```
┌─────────────────────────────────────────────────────────┐
│                   Logging Architecture                  │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │         Log Sources                          │      │
│  │  ┌────────────┐  ┌────────────┐             │      │
│  │  │ ECS Tasks  │  │ CloudWatch │             │      │
│  │  │ (awslogs)  │  │ Log Groups │             │      │
│  │  └─────┬──────┘  └─────┬──────┘             │      │
│  └────────┼───────────────┼──────────────────────┘      │
│           │               │                             │
│           ▼               ▼                             │
│  ┌──────────────────────────────────────────────┐      │
│  │           Promtail                           │      │
│  │  - CloudWatch scraping                       │      │
│  │  - Log parsing (JSON, regex)                 │      │
│  │  - Label extraction                          │      │
│  │  - Rate limiting                             │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │ Push logs                            │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Loki Distributor                   │      │
│  │  - Load balancing                            │      │
│  │  - Validation                                │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Loki Ingester                      │      │
│  │  - Log buffering                             │      │
│  │  - Chunk creation                            │      │
│  │  - Compression (gzip)                        │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Storage Layer                      │      │
│  │  ┌──────────────┐  ┌────────────────┐       │      │
│  │  │  Index (S3)  │  │  Chunks (S3)   │       │      │
│  │  │  BoltDB      │  │  Compressed    │       │      │
│  │  └──────────────┘  └────────────────┘       │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Loki Querier                       │      │
│  │  - LogQL execution                           │      │
│  │  - Index lookup                              │      │
│  │  - Chunk decompression                       │      │
│  │  - Result merging                            │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Grafana                            │      │
│  │  - Log exploration                           │      │
│  │  - Log dashboards                            │      │
│  └──────────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────┘
```

### 3. Tracing Pipeline (Jaeger)

```
┌─────────────────────────────────────────────────────────┐
│               Distributed Tracing Architecture          │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │         Application Services                 │      │
│  │  ┌────────────┐  ┌────────────┐             │      │
│  │  │ Service A  │  │ Service B  │             │      │
│  │  │ (OTLP)     │  │ (OTLP)     │             │      │
│  │  └─────┬──────┘  └─────┬──────┘             │      │
│  └────────┼───────────────┼──────────────────────┘      │
│           │ Traces        │ Traces                     │
│           ▼               ▼                             │
│  ┌──────────────────────────────────────────────┐      │
│  │       Jaeger Collector (OTLP gRPC)          │      │
│  │  - Trace reception                           │      │
│  │  - Validation                                │      │
│  │  - Batching                                  │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │       Trace Storage (Elasticsearch/S3)       │      │
│  │  - Span indexing                             │      │
│  │  - Trace storage                             │      │
│  │  - Retention policy (7 days)                 │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │           Jaeger Query                       │      │
│  │  - Trace search                              │      │
│  │  - Service dependency graph                  │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ├───────────┐                           │
│                 ▼           ▼                           │
│  ┌──────────────────┐  ┌──────────────────┐           │
│  │  Jaeger UI       │  │    Grafana       │           │
│  │  - Trace viz     │  │    - Trace panel │           │
│  └──────────────────┘  └──────────────────┘           │
└─────────────────────────────────────────────────────────┘
```

---

## Data Flow Diagrams

### Metrics Flow

```
ECS Task ──(1)──> /metrics endpoint
              │
              │ (2) Prometheus scrapes every 30s
              ▼
         Prometheus TSDB
              │
              │ (3) Store with labels
              ▼
         Time Series Data
              │
              ├──(4a)──> Alert Rules ──> Alertmanager ──> Slack/Email
              │
              └──(4b)──> Grafana Queries ──> Dashboards
```

### Logs Flow

```
ECS Task ──(1)──> stdout/stderr
              │
              │ (2) awslogs driver
              ▼
       CloudWatch Logs
              │
              │ (3) Promtail scrapes
              ▼
           Promtail
              │
              │ (4) Parse & label
              ▼
        Loki Distributor
              │
              │ (5) Buffer & compress
              ▼
         Loki Ingester
              │
              ├──(6a)──> Index (S3)
              │
              └──(6b)──> Chunks (S3)
                          │
                          │ (7) Query via LogQL
                          ▼
                      Grafana Explore
```

### Traces Flow

```
Application Code ──(1)──> OpenTelemetry SDK
                            │
                            │ (2) OTLP gRPC
                            ▼
                     Jaeger Collector
                            │
                            │ (3) Batch & store
                            ▼
                    Trace Storage (ES/S3)
                            │
                            │ (4) Query traces
                            ▼
                      Jaeger Query API
                            │
                            ├──(5a)──> Jaeger UI
                            │
                            └──(5b)──> Grafana Tempo panel
```

---

## Network Architecture

### VPC Design

```
┌────────────────────────────────────────────────────────────┐
│                    VPC (10.0.0.0/16)                       │
│                                                            │
│  ┌──────────────────────────────────────────────────┐     │
│  │         Availability Zone A (us-east-1a)         │     │
│  │                                                  │     │
│  │  ┌────────────────────────────────────────┐     │     │
│  │  │  Public Subnet (10.0.1.0/24)           │     │     │
│  │  │  - ALB                                 │     │     │
│  │  │  - NAT Gateway                         │     │     │
│  │  └────────────────────────────────────────┘     │     │
│  │                                                  │     │
│  │  ┌────────────────────────────────────────┐     │     │
│  │  │  Private Subnet (10.0.11.0/24)         │     │     │
│  │  │  - EC2 (Observability)                 │     │     │
│  │  │  - ECS Tasks                           │     │     │
│  │  │  - VPC Endpoints                       │     │     │
│  │  └────────────────────────────────────────┘     │     │
│  └──────────────────────────────────────────────────┘     │
│                                                            │
│  ┌──────────────────────────────────────────────────┐     │
│  │         Availability Zone B (us-east-1b)         │     │
│  │                                                  │     │
│  │  ┌────────────────────────────────────────┐     │     │
│  │  │  Public Subnet (10.0.2.0/24)           │     │     │
│  │  │  - ALB                                 │     │     │
│  │  │  - NAT Gateway                         │     │     │
│  │  └────────────────────────────────────────┘     │     │
│  │                                                  │     │
│  │  ┌────────────────────────────────────────┐     │     │
│  │  │  Private Subnet (10.0.12.0/24)         │     │     │
│  │  │  - ECS Tasks                           │     │     │
│  │  │  - VPC Endpoints                       │     │     │
│  │  └────────────────────────────────────────┘     │     │
│  └──────────────────────────────────────────────────┘     │
└────────────────────────────────────────────────────────────┘
```

### Security Groups

```
┌─────────────────────────────────────────────────────────┐
│              Security Group Architecture                │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │  ALB Security Group (sg-alb)                 │      │
│  │  Ingress:                                    │      │
│  │    - 443/TCP from 0.0.0.0/0 (HTTPS)          │      │
│  │    - 80/TCP from 0.0.0.0/0 (HTTP redirect)   │      │
│  │  Egress:                                     │      │
│  │    - All to sg-observability                 │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │  Observability Host SG (sg-observability)    │      │
│  │  Ingress:                                    │      │
│  │    - 3000/TCP from sg-alb (Grafana)          │      │
│  │    - 9090/TCP from sg-ecs (Prometheus)       │      │
│  │    - 22/TCP from YOUR_IP/32 (SSH)            │      │
│  │  Egress:                                     │      │
│  │    - All to 0.0.0.0/0                        │      │
│  └──────────────┬───────────────────────────────┘      │
│                 │                                       │
│                 ▼                                       │
│  ┌──────────────────────────────────────────────┐      │
│  │  ECS Tasks Security Group (sg-ecs)           │      │
│  │  Ingress:                                    │      │
│  │    - 9090/TCP from sg-observability          │      │
│  │    - 8080/TCP from sg-alb                    │      │
│  │  Egress:                                     │      │
│  │    - All to 0.0.0.0/0                        │      │
│  └──────────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────┘
```

---

## Security Architecture

### Defense in Depth

```
┌─────────────────────────────────────────────────────────┐
│                Security Layers                          │
│                                                         │
│  Layer 7: Application                                  │
│    - Grafana authentication (OAuth/LDAP)               │
│    - API key management                                │
│    - RBAC for dashboards                               │
│                                                         │
│  Layer 6: TLS/Encryption                               │
│    - TLS 1.3 only                                      │
│    - ACM managed certificates                          │
│    - S3 encryption at rest (SSE-S3)                    │
│                                                         │
│  Layer 5: Network Access                               │
│    - ALB with WAF                                      │
│    - Security groups (least privilege)                 │
│    - NACLs for subnet isolation                        │
│                                                         │
│  Layer 4: Identity & Access                            │
│    - IAM roles (no long-lived keys)                    │
│    - Secrets Manager for credentials                   │
│    - SSM Session Manager (no SSH keys)                 │
│                                                         │
│  Layer 3: Data Protection                              │
│    - VPC endpoints (no internet traffic)               │
│    - S3 bucket policies                                │
│    - KMS encryption for sensitive data                 │
│                                                         │
│  Layer 2: Monitoring & Detection                       │
│    - CloudTrail logging                                │
│    - GuardDuty threat detection                        │
│    - Config compliance rules                           │
│                                                         │
│  Layer 1: Compliance & Governance                      │
│    - Terraform Sentinel policies                       │
│    - AWS Organizations SCPs                            │
│    - Regular security audits                           │
└─────────────────────────────────────────────────────────┘
```

---

## Scaling Architecture

### Horizontal Scaling

```
┌─────────────────────────────────────────────────────────┐
│              Component Scaling Strategy                 │
│                                                         │
│  Prometheus:                                            │
│    - Vertical scaling (increase EC2 instance size)      │
│    - Federation for multi-cluster                      │
│    - Remote write to Thanos/Cortex for long-term       │
│                                                         │
│  Loki:                                                  │
│    - Horizontal scaling (microservices mode)            │
│    - Separate ingesters, queriers, compactors          │
│    - S3 for unlimited storage                          │
│                                                         │
│  Grafana:                                               │
│    - Multiple instances behind ALB                      │
│    - Shared database (RDS)                             │
│    - Session affinity for consistency                   │
│                                                         │
│  ECS Services:                                          │
│    - Auto-scaling based on metrics                     │
│    - Target tracking (CPU, memory, custom)             │
│    - Step scaling for sudden spikes                    │
└─────────────────────────────────────────────────────────┘
```

---

## Disaster Recovery Architecture

### Backup Strategy

```
┌─────────────────────────────────────────────────────────┐
│              Backup & Recovery Architecture             │
│                                                         │
│  RTO: 4 hours  |  RPO: 1 hour                          │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │         Continuous Backups                   │      │
│  │                                              │      │
│  │  Grafana Dashboards:                         │      │
│  │    - JSON export to S3 (hourly)              │      │
│  │    - Version controlled in Git               │      │
│  │                                              │      │
│  │  Prometheus Data:                            │      │
│  │    - Snapshot to S3 (daily)                  │      │
│  │    - 30-day retention                        │      │
│  │                                              │      │
│  │  Loki Logs:                                  │      │
│  │    - Already in S3 (durable)                 │      │
│  │    - Cross-region replication               │      │
│  │                                              │      │
│  │  Configuration Files:                        │      │
│  │    - Git repository (source of truth)        │      │
│  │    - S3 backup (encrypted)                   │      │
│  └──────────────────────────────────────────────┘      │
│                                                         │
│  ┌──────────────────────────────────────────────┐      │
│  │         Disaster Recovery Plan               │      │
│  │                                              │      │
│  │  Step 1: Detect failure (5 min)              │      │
│  │  Step 2: Trigger DR automation (10 min)      │      │
│  │  Step 3: Restore infrastructure (2 hours)    │      │
│  │  Step 4: Restore data (1 hour)               │      │
│  │  Step 5: Validate & switch traffic (1 hour)  │      │
│  └──────────────────────────────────────────────┘      │
└─────────────────────────────────────────────────────────┘
```

---

## Technology Stack

| Layer | Technology | Purpose |
|-------|-----------|---------|
| Metrics | Prometheus | Time-series metrics collection |
| Logs | Loki + Promtail | Log aggregation and querying |
| Traces | Jaeger | Distributed tracing |
| Visualization | Grafana | Dashboards and exploration |
| Alerting | Alertmanager | Alert routing and notifications |
| Infrastructure | Terraform | Infrastructure as Code |
| Container Orchestration | Amazon ECS | Container management |
| Storage | Amazon S3 | Object storage for logs/backups |
| Secrets | AWS Secrets Manager | Credential management |
| Load Balancing | AWS ALB | Application load balancing |
| DNS | AWS Route53 | DNS management |
| CDN | AWS CloudFront | Content delivery (optional) |

---

## Performance Characteristics

| Component | Throughput | Latency | Storage |
|-----------|-----------|---------|---------|
| Prometheus | 1M samples/s | < 100ms query | ~1GB per 1M samples/day |
| Loki | 100K logs/s | < 500ms query | Compressed in S3 |
| Jaeger | 10K spans/s | < 200ms trace lookup | 7-day retention |
| Grafana | 100 concurrent users | < 2s dashboard load | Minimal (metadata only) |

---

## Reference Documentation

- [Security Architecture](./SECURITY-ARCHITECTURE.md)
- [Disaster Recovery Plan](./DISASTER-RECOVERY.md)
- [Incident Response Runbooks](./runbooks/)
- [Scaling Guide](./SCALING-GUIDE.md)
- [Cost Optimization](./COST-OPTIMIZATION.md)
