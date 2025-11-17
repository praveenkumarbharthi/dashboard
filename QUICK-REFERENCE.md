# 🚀 Quick Reference Card - AWS Production Deployment

## 📋 Files You Need to Edit

| File | What to Change | Example |
|------|----------------|---------|
| `terraform/terraform.tfvars` | AWS region, VPC ID, subnet IDs, key name, your IP | `vpc_id = "vpc-abc123"` |
| `prometheus/prometheus.production.yml` | AWS region, ECS cluster name | `region: us-east-1` |
| `loki/loki-config.production.yml` | S3 bucket name, AWS region | `s3://us-east-1/my-loki-bucket` |
| `promtail/promtail-config.production.yml` | CloudWatch log group names | `/ecs/my-cluster` |
| `alertmanager/alertmanager.production.yml` | Slack webhook, email settings | `api_url: 'https://hooks.slack.com/...'` |

## 🎯 Deployment in 5 Steps

```bash
# Step 1: Validate AWS setup
bash scripts/validate-aws-setup.sh

# Step 2: Configure Terraform
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
vim terraform/terraform.tfvars  # Edit with your values

# Step 3: Create S3 bucket for Loki
aws s3 mb s3://my-loki-bucket-$(date +%s) --region us-east-1

# Step 4: Deploy infrastructure
cd terraform/ && terraform init && terraform apply

# Step 5: Deploy monitoring stack
EC2_IP=$(terraform output -raw observability_host_public_ip)
ssh -i ~/.ssh/my-key.pem ec2-user@$EC2_IP
# On EC2: git clone <repo> && cd <repo> && docker compose -f docker-compose.prod.yml up -d
```

## 🔧 Essential AWS Commands

```bash
# Get your VPC ID
aws ec2 describe-vpcs --query 'Vpcs[*].[VpcId,Tags[?Key==`Name`].Value|[0]]' --output table

# Get your subnet IDs
aws ec2 describe-subnets --query 'Subnets[*].[SubnetId,VpcId,AvailabilityZone]' --output table

# Get your EC2 key pairs
aws ec2 describe-key-pairs --query 'KeyPairs[*].KeyName' --output table

# Get your public IP (for security groups)
curl ifconfig.me

# Create S3 bucket
aws s3 mb s3://my-loki-bucket --region us-east-1

# Test AWS credentials
aws sts get-caller-identity
```

## 📊 Access URLs After Deployment

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | `http://<EC2_IP>` | admin / admin |
| Prometheus | Internal only | N/A |
| Loki | Internal only | N/A |
| Jaeger | Internal only | N/A |
| Alertmanager | `http://<EC2_IP>:9093` | None |

## 🔍 Troubleshooting Commands

```bash
# Check if all containers are running
ssh ec2-user@<EC2_IP>
docker compose -f docker-compose.prod.yml ps

# View logs
docker compose -f docker-compose.prod.yml logs -f grafana
docker compose -f docker-compose.prod.yml logs -f prometheus
docker compose -f docker-compose.prod.yml logs -f loki

# Restart a service
docker compose -f docker-compose.prod.yml restart grafana

# Check Prometheus targets
curl http://localhost:9090/api/v1/targets | jq

# Check Loki health
curl http://localhost:3100/ready

# Test Grafana
curl http://localhost:3000/api/health
```

## 🚨 Common Issues & Fixes

| Problem | Solution |
|---------|----------|
| Terraform can't find VPC | Update `vpc_id` in terraform.tfvars |
| Prometheus not discovering services | Check region and cluster name in prometheus.production.yml |
| Loki can't write to S3 | Verify S3 bucket name and IAM permissions |
| Can't access Grafana | Check security group `allowed_cidrs` includes your IP |
| Alerts not sending | Update Slack webhook in alertmanager.production.yml |

## 💰 Cost Breakdown

| Resource | Size | Monthly Cost |
|----------|------|--------------|
| EC2 (t3a.medium) | 2 vCPU, 4GB RAM | ~$30 |
| EBS (30GB) | Standard SSD | ~$3 |
| S3 (Loki logs) | 100GB | ~$2 |
| CloudWatch Logs | 5GB | ~$2.50 |
| Data Transfer | 5GB | ~$0.50 |
| **TOTAL** | | **~$38/month** |

## 🔐 Security Checklist

- [ ] Change `allowed_cidrs` from `0.0.0.0/0` to your IP
- [ ] Change Grafana password from default admin/admin
- [ ] Use IAM roles (not access keys)
- [ ] Enable S3 encryption
- [ ] Set up HTTPS (add ALB or reverse proxy)
- [ ] Rotate credentials regularly

## 📚 Documentation Quick Links

- **MIGRATION-SUMMARY.md** - Overview and what changed
- **MIGRATION-GUIDE.md** - Detailed step-by-step guide
- **DEPLOYMENT-CHECKLIST.md** - Don't miss any steps
- **docs/ecs-guide.md** - ECS-specific deployment

## 🎓 Learning Resources

- Prometheus: https://prometheus.io/docs/
- Loki: https://grafana.com/docs/loki/
- Grafana: https://grafana.com/docs/grafana/
- Terraform: https://terraform.io/docs/
- ECS: https://docs.aws.amazon.com/ecs/

## 💡 Pro Tips

1. **Start Small**: Deploy with t3a.small first, scale up if needed
2. **Use Spot Instances**: Save ~50% on EC2 costs
3. **Set Retention**: Limit Prometheus to 15 days, Loki to 30 days
4. **Monitor Costs**: Set up AWS billing alerts
5. **Backup Dashboards**: Export Grafana dashboards to Git
6. **Use SSM**: Instead of SSH, use AWS Systems Manager Session Manager
7. **Enable TLS**: Add ALB with ACM certificate for HTTPS
8. **Tag Everything**: Use consistent tags for cost allocation

## 🆘 Get Help

1. Run validation: `bash scripts/validate-aws-setup.sh`
2. Check logs: `docker compose logs -f <service>`
3. Verify configs: Look for `.production.yml` files
4. Review checklist: `DEPLOYMENT-CHECKLIST.md`
5. Read guide: `MIGRATION-GUIDE.md`

---

**Ready to deploy? Run**: `bash scripts/deploy-to-aws.sh` 🚀
