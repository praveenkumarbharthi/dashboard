# Managed Services Migration Guide

## Overview

As your observability platform grows, you may want to migrate from self-hosted services to AWS managed services for better scalability, reliability, and reduced operational overhead.

---

## Migration Paths

### Current Architecture (Self-Hosted)
```
┌─────────────────────────────────────┐
│       EC2 Instance                  │
│  ┌──────────────────────────────┐  │
│  │ Docker Compose:              │  │
│  │ - Prometheus (self-hosted)   │  │
│  │ - Grafana (self-hosted)      │  │
│  │ - Loki (self-hosted)         │  │
│  └──────────────────────────────┘  │
└─────────────────────────────────────┘
```

**Pros:**
- Full control
- Lower cost ($38/month)
- Customizable

**Cons:**
- Manual scaling
- Manual backups
- Maintenance overhead
- Single point of failure

### Target Architecture (Managed Services)
```
┌─────────────────────────────────────────────┐
│  AWS Managed Services                       │
│  ┌──────────────────────────────────────┐  │
│  │ Amazon Managed Prometheus (AMP)      │  │
│  │ - Auto-scaling                       │  │
│  │ - High availability                  │  │
│  │ - Managed backups                    │  │
│  └──────────────────────────────────────┘  │
│  ┌──────────────────────────────────────┐  │
│  │ Amazon Managed Grafana (AMG)         │  │
│  │ - SSO integration                    │  │
│  │ - Auto-scaling                       │  │
│  │ - Built-in alerting                  │  │
│  └──────────────────────────────────────┘  │
└─────────────────────────────────────────────┘
```

**Pros:**
- Auto-scaling
- High availability (99.9% SLA)
- Automatic backups
- SSO/SAML integration
- Reduced maintenance
- Security compliance

**Cons:**
- Higher cost (~$150-300/month)
- Less customization
- AWS vendor lock-in

---

## Migration Decision Tree

### When to Stay Self-Hosted

✅ **Keep self-hosted if:**
- Monthly costs are critical (<$50/month budget)
- You have < 10 ECS services to monitor
- Your team has ops capacity
- You need specific Prometheus/Grafana versions
- Metrics retention < 15 days
- You're in development/staging environments

### When to Migrate to Managed Services

✅ **Migrate to managed if:**
- Monthly costs are flexible (>$150/month acceptable)
- You have > 20 ECS services to monitor
- Your team lacks ops capacity
- You need 99.9% uptime SLA
- You need long-term retention (>30 days)
- You need SSO/SAML integration
- You're in production with strict compliance
- You need multi-region deployment

---

## Migration Path 1: Amazon Managed Prometheus (AMP)

### Benefits
- **Auto-scaling**: Handles millions of metrics
- **PromQL compatible**: No query changes needed
- **Durability**: 11 9's (99.999999999%)
- **Integrated**: Works with ECS Service Discovery
- **Pay-per-use**: No upfront costs

### Cost Estimate
```
Metric samples ingested: $0.30 per 10M samples
Metric samples stored:   $0.03 per GB-month
Queries processed:       $0.01 per 1M samples

Example (100 services, 1000 metrics each):
- Ingestion: ~$45/month
- Storage:   ~$15/month
- Queries:   ~$10/month
Total:       ~$70/month
```

### Migration Steps

#### Step 1: Create AMP Workspace
```bash
aws amp create-workspace --alias observability-prod --region us-east-1

# Save workspace ID
AMP_WORKSPACE_ID=$(aws amp list-workspaces --query 'workspaces[0].workspaceId' --output text)
AMP_ENDPOINT=$(aws amp describe-workspace --workspace-id $AMP_WORKSPACE_ID --query 'workspace.prometheusEndpoint' --output text)
```

#### Step 2: Configure Remote Write
Update `prometheus/prometheus.production.yml`:

```yaml
remote_write:
  - url: https://aps-workspaces.us-east-1.amazonaws.com/workspaces/${AMP_WORKSPACE_ID}/api/v1/remote_write
    queue_config:
      max_samples_per_send: 1000
      max_shards: 200
      capacity: 2500
    sigv4:
      region: us-east-1
```

#### Step 3: Update IAM Role
```bash
# Create IAM policy for AMP
cat > amp-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "aps:RemoteWrite",
        "aps:QueryMetrics",
        "aps:GetSeries",
        "aps:GetLabels",
        "aps:GetMetricMetadata"
      ],
      "Resource": "arn:aws:aps:us-east-1:*:workspace/${AMP_WORKSPACE_ID}"
    }
  ]
}
EOF

aws iam create-policy --policy-name ObservabilityAMPAccess --policy-document file://amp-policy.json
```

#### Step 4: Test Dual-Write
Keep self-hosted Prometheus running while testing AMP:

```yaml
remote_write:
  - url: https://aps-workspaces.us-east-1.amazonaws.com/workspaces/${AMP_WORKSPACE_ID}/api/v1/remote_write
    # AMP write
  
  - url: http://localhost:9090/api/v1/write
    # Local Prometheus (for testing)
```

#### Step 5: Migrate Grafana to AMP
Update Grafana datasource:

```yaml
datasources:
  - name: Prometheus-AMP
    type: prometheus
    url: https://aps-workspaces.us-east-1.amazonaws.com/workspaces/${AMP_WORKSPACE_ID}
    jsonData:
      httpMethod: POST
      sigV4Auth: true
      sigV4AuthType: default
      sigV4Region: us-east-1
```

#### Step 6: Cutover
1. Test all dashboards with AMP datasource
2. Update alerts to use AMP
3. Stop self-hosted Prometheus
4. Monitor for 24-48 hours
5. Decommission self-hosted if stable

---

## Migration Path 2: Amazon Managed Grafana (AMG)

### Benefits
- **SSO Integration**: SAML, OAuth, LDAP
- **Workspace Isolation**: Multi-tenant support
- **Auto-updates**: Always latest Grafana version
- **Plugin Management**: Curated plugin marketplace
- **Compliance**: SOC, PCI, HIPAA certified

### Cost Estimate
```
Editor users:  $9/user/month
Viewer users:  Free

Example (5 editors, 20 viewers):
- Editors: $45/month
- Viewers: $0
Total:     $45/month
```

### Migration Steps

#### Step 1: Create AMG Workspace
```bash
aws grafana create-workspace \
  --workspace-name observability-prod \
  --account-access-type CURRENT_ACCOUNT \
  --authentication-providers AWS_SSO \
  --permission-type SERVICE_MANAGED \
  --region us-east-1

# Get workspace URL
AMG_URL=$(aws grafana describe-workspace --workspace-id ${WORKSPACE_ID} --query 'workspace.endpoint' --output text)
```

#### Step 2: Configure SSO (Optional)
```bash
# Enable AWS SSO
aws grafana update-workspace-authentication \
  --workspace-id ${WORKSPACE_ID} \
  --authentication-providers AWS_SSO SAML
```

#### Step 3: Export Self-Hosted Dashboards
```bash
# Export all dashboards
for dash_uid in $(curl -s -u admin:admin http://localhost:3002/api/search?type=dash-db | jq -r '.[].uid'); do
  curl -s -u admin:admin http://localhost:3002/api/dashboards/uid/$dash_uid | jq '.dashboard' > dashboard-${dash_uid}.json
done
```

#### Step 4: Import to AMG
```bash
# Use Grafana API or Terraform to import
for file in dashboard-*.json; do
  curl -X POST \
    -H "Content-Type: application/json" \
    -d @$file \
    https://${AMG_URL}/api/dashboards/db
done
```

#### Step 5: Connect AMG to AMP
Configure AMP as datasource in AMG:

```bash
aws grafana create-workspace-service-account \
  --workspace-id ${WORKSPACE_ID} \
  --grafana-role ADMIN \
  --name amp-datasource

# Add AMP datasource via Terraform or API
```

---

## Migration Path 3: Hybrid Approach (Recommended)

### Recommended Strategy

**Phase 1: Migrate Prometheus → AMP**
- Lower risk (Prometheus is stateless)
- Test with dual-write
- Easy rollback

**Phase 2: Keep Grafana Self-Hosted**
- Connect to AMP datasource
- Lower cost (no AMG fees)
- Maintain customization

**Phase 3: Evaluate AMG Later**
- Migrate when SSO is required
- Or when team grows >10 users

### Hybrid Architecture
```
┌─────────────────────────────────────┐
│  Amazon Managed Prometheus (AMP)   │  ← Managed, scalable
│  - Metrics storage                  │
│  - PromQL queries                   │
└─────────────────────────────────────┘
              ↑
              │ Remote write
              │
┌─────────────────────────────────────┐
│  Self-Hosted (EC2)                  │
│  ┌──────────────────────────────┐  │
│  │ Grafana (Docker)             │  │  ← Self-hosted, lower cost
│  │ Loki (Docker + S3)           │  │
│  │ Alertmanager (Docker)        │  │
│  └──────────────────────────────┘  │
└─────────────────────────────────────┘
```

**Cost:** ~$100/month (AMP $70 + EC2 $30)
**Benefit:** Best of both worlds

---

## Alternative: Grafana Cloud

### When to Consider Grafana Cloud

✅ **Choose Grafana Cloud if:**
- You want fully managed (Grafana + Prometheus + Loki)
- You need global availability
- You don't want AWS lock-in
- You need advanced features (ML, SLO management)

### Grafana Cloud Cost
```
Free Tier:
- 10K metrics
- 50GB logs
- 50GB traces

Paid Tier:
- $8-12 per 10K metrics/month
- $0.50 per GB logs/month
- $0.50 per GB traces/month

Example (100 services):
- Metrics: ~$80/month
- Logs:    ~$30/month
- Traces:  ~$20/month
Total:     ~$130/month
```

### Migration to Grafana Cloud

```bash
# Install Grafana Agent (replaces Prometheus)
wget https://github.com/grafana/agent/releases/latest/download/agent-linux-amd64.zip

# Configure remote write
cat > agent.yaml <<EOF
metrics:
  global:
    remote_write:
      - url: https://prometheus-prod-us-central-0.grafana.net/api/prom/push
        basic_auth:
          username: ${GRAFANA_CLOUD_USER}
          password: ${GRAFANA_CLOUD_API_KEY}
EOF
```

---

## Migration Checklist

### Pre-Migration
- [ ] Estimate current metrics volume (samples/sec)
- [ ] Calculate cost for managed services
- [ ] Get stakeholder approval for cost increase
- [ ] Test PromQL queries work with managed service
- [ ] Export all dashboards and alerts
- [ ] Document custom configurations

### During Migration
- [ ] Create managed service workspace
- [ ] Configure dual-write (self-hosted + managed)
- [ ] Run parallel for 1-2 weeks
- [ ] Verify data accuracy
- [ ] Test all dashboards
- [ ] Test all alerts
- [ ] Update runbooks with new endpoints

### Post-Migration
- [ ] Monitor costs daily for first week
- [ ] Verify SLA metrics
- [ ] Update documentation
- [ ] Train team on new UI/features
- [ ] Decommission self-hosted (after 1 month)
- [ ] Archive self-hosted configs

---

## Rollback Plan

### If Migration Fails

**AMP Rollback:**
1. Stop remote_write to AMP
2. Restart self-hosted Prometheus
3. Verify local scraping works
4. Update Grafana datasource back to local

**AMG Rollback:**
1. Keep self-hosted Grafana running during migration
2. Update DNS/ALB to point back to self-hosted
3. Import any new dashboards created in AMG

**Time to Rollback:** < 1 hour (if self-hosted still running)

---

## Comparison Matrix

| Feature | Self-Hosted | AMP + Self Grafana | AMP + AMG | Grafana Cloud |
|---------|------------|-------------------|-----------|---------------|
| **Monthly Cost** | $38 | $100 | $145 | $130 |
| **Ops Overhead** | High | Medium | Low | Very Low |
| **Scalability** | Limited | High | High | Very High |
| **SLA** | None | 99.9% | 99.9% | 99.95% |
| **SSO** | Manual | Manual | Built-in | Built-in |
| **Retention** | 15 days | 150 days | 150 days | Custom |
| **Multi-Region** | Manual | Easy | Easy | Global |
| **Vendor Lock** | None | AWS | AWS | Grafana |

---

## Recommended Path

### For Small Teams (<5 engineers)
**Start:** Self-hosted EC2 ($38/month)
**Scale to:** AMP + Self Grafana ($100/month) when > 20 services

### For Medium Teams (5-20 engineers)
**Start:** AMP + Self Grafana ($100/month)
**Scale to:** AMP + AMG ($145/month) when SSO needed

### For Large Teams (>20 engineers)
**Start:** AMP + AMG ($145/month)
**Scale to:** Multi-region AMP + AMG (~$300/month)

### For Multi-Cloud
**Start:** Grafana Cloud ($130/month)
**Benefit:** Works across AWS, GCP, Azure

---

## Next Steps

1. **Calculate your metrics volume:**
   ```bash
   # Query Prometheus
   rate(prometheus_tsdb_head_samples_appended_total[1h])
   ```

2. **Estimate managed service costs:**
   - Use AWS Pricing Calculator
   - Add 20% buffer for growth

3. **Test with dual-write:**
   - Run parallel for 2 weeks
   - Compare query results
   - Validate data completeness

4. **Plan cutover:**
   - Low-traffic window
   - Team availability for 24hr monitoring
   - Rollback plan ready

---

## Support Resources

- **AWS AMP Docs**: https://docs.aws.amazon.com/prometheus/
- **AWS AMG Docs**: https://docs.aws.amazon.com/grafana/
- **Grafana Cloud**: https://grafana.com/products/cloud/
- **Migration Guide**: https://grafana.com/docs/grafana-cloud/migration/

For questions, contact your AWS TAM or Grafana Solutions Architect.
