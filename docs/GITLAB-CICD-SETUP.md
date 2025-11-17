# GitLab CI/CD Setup Guide

This guide walks you through setting up the complete CI/CD pipeline for the Observability Platform on GitLab.

## Table of Contents
- [Overview](#overview)
- [Prerequisites](#prerequisites)
- [GitLab CI/CD Variables](#gitlab-cicd-variables)
- [Pipeline Stages](#pipeline-stages)
- [Setup Steps](#setup-steps)
- [Running the Pipeline](#running-the-pipeline)
- [Troubleshooting](#troubleshooting)

## Overview

The GitLab CI/CD pipeline automates:
- **Security scanning**: Terraform, Docker, secrets, dependencies
- **Testing**: Unit tests, integration tests
- **Building**: Docker images
- **Deployment**: Infrastructure (Terraform) and application (Docker Compose)
- **Validation**: Post-deployment health checks

## Prerequisites

### 1. AWS Account Setup
- AWS account with appropriate permissions
- IAM user with:
  - EC2 full access
  - S3 read/write access
  - VPC access
  - CloudWatch access

### 2. GitLab Project
- GitLab project with repository pushed
- GitLab Runner configured (or use shared runners)

### 3. EC2 Instance
- EC2 instance launched (or let Terraform create it)
- Security group allowing SSH (port 22) from your IP
- SSH key pair created and downloaded

## GitLab CI/CD Variables

Navigate to **Settings > CI/CD > Variables** in your GitLab project and add these variables:

### Required AWS Credentials

| Variable Name | Value | Protected | Masked | Description |
|--------------|-------|-----------|--------|-------------|
| `AWS_ACCESS_KEY_ID` | Your AWS access key | ✓ | ✓ | AWS credentials for Terraform |
| `AWS_SECRET_ACCESS_KEY` | Your AWS secret key | ✓ | ✓ | AWS credentials for Terraform |
| `AWS_DEFAULT_REGION` | `us-east-1` | ✗ | ✗ | AWS region for deployment |

### Required EC2 Configuration

| Variable Name | Value | Protected | Masked | Description |
|--------------|-------|-----------|--------|-------------|
| `EC2_HOST` | `<your-ec2-public-ip>` | ✓ | ✗ | EC2 instance public IP or DNS |
| `EC2_USER` | `ec2-user` or `ubuntu` | ✗ | ✗ | SSH username for EC2 instance |
| `EC2_SSH_KEY` | Contents of private key | ✓ | ✓ | Private SSH key (entire file) |
| `REPO_DIR` | `/opt/observability` | ✗ | ✗ | Directory on EC2 for code |

### Optional Configuration

| Variable Name | Value | Protected | Masked | Description |
|--------------|-------|-----------|--------|-------------|
| `CI_ENVIRONMENT_NAME` | `production` | ✗ | ✗ | Environment name (prod/staging/dev) |
| `GRAFANA_USER` | `admin` | ✗ | ✗ | Grafana admin username |
| `GRAFANA_PASSWORD` | `your-password` | ✓ | ✓ | Grafana admin password |

### How to Add Variables

1. Go to your GitLab project
2. Navigate to **Settings > CI/CD**
3. Expand **Variables** section
4. Click **Add variable** for each entry above
5. Set **Protected** flag for production-only variables
6. Set **Masked** flag for sensitive values

**Important**: For `EC2_SSH_KEY`, paste the entire private key file contents including:
```
-----BEGIN RSA PRIVATE KEY-----
...
-----END RSA PRIVATE KEY-----
```

## Pipeline Stages

The pipeline consists of 6 stages:

### 1. **Validate** (Always runs)
- **yaml-lint**: Validates YAML syntax across all files
- **terraform-validate**: Checks Terraform configuration syntax

### 2. **Security** (Always runs)
- **security-scan**: Runs comprehensive security scanning:
  - Terraform security (tfsec, checkov)
  - Docker image scanning (trivy)
  - Dependency vulnerabilities (safety)
  - Configuration security checks
- **secrets-detection**: Scans for hardcoded AWS keys, private keys, passwords

**Pipeline blocks if**: Critical or high severity security issues found

### 3. **Test** (Always runs)
- **python-unit-tests**: Runs pytest on sample app (93% coverage)
  - Generates coverage reports
  - Fails if tests don't pass

### 4. **Build** (Always runs)
- **build-docker-images**: Builds all Docker images from docker-compose
- **build-sample-app**: Builds sample application image

### 5. **Deploy** (Manual trigger on main branch)
- **deploy-infrastructure**: Runs Terraform to provision AWS resources
  - Creates/updates EC2 instance
  - Configures security groups
  - Stores state in S3 backend
- **deploy-application**: Syncs code to EC2 and starts Docker Compose
  - Uses rsync to copy files
  - Runs docker-compose.prod.yml
  - Starts all observability services

### 6. **Verify** (Runs after successful deployment)
- **health-check**: Validates all services are healthy
  - Checks 6 services (Grafana, Prometheus, Loki, Alertmanager, Jaeger, Promtail)
  - Validates Docker containers
  - Checks data flow
  - Verifies system resources
- **integration-tests**: Runs dashboard validation tests
  - Tests Grafana datasources
  - Validates Prometheus targets
  - Checks Loki logs

## Setup Steps

### Step 1: Configure AWS Credentials

```bash
# Create IAM user with programmatic access
aws iam create-user --user-name gitlab-ci

# Attach necessary policies
aws iam attach-user-policy \
  --user-name gitlab-ci \
  --policy-arn arn:aws:iam::aws:policy/AmazonEC2FullAccess

aws iam attach-user-policy \
  --user-name gitlab-ci \
  --policy-arn arn:aws:iam::aws:policy/AmazonS3FullAccess

# Create access key
aws iam create-access-key --user-name gitlab-ci
```

Save the `AccessKeyId` and `SecretAccessKey` - you'll add these to GitLab variables.

### Step 2: Launch EC2 Instance (Manual Method)

If you want to use an existing EC2 instance instead of Terraform:

```bash
# Launch Ubuntu instance (or use AWS Console)
aws ec2 run-instances \
  --image-id ami-0c55b159cbfafe1f0 \
  --instance-type t3.medium \
  --key-name observability-key \
  --security-group-ids sg-xxxxxx \
  --subnet-id subnet-xxxxxx \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=observability-platform}]'
```

Or let Terraform create it (recommended) - skip to Step 3.

### Step 3: Configure Terraform Backend

Create S3 bucket for Terraform state:

```bash
aws s3 mb s3://observability-terraform-state-<your-account-id>
aws s3api put-bucket-versioning \
  --bucket observability-terraform-state-<your-account-id> \
  --versioning-configuration Status=Enabled
```

Update `terraform/main.tf` backend configuration:

```hcl
terraform {
  backend "s3" {
    bucket = "observability-terraform-state-<your-account-id>"
    key    = "observability/terraform.tfstate"
    region = "us-east-1"
  }
}
```

### Step 4: Prepare EC2 Instance

SSH into your EC2 instance and prepare it:

```bash
# SSH into EC2
ssh -i ~/.ssh/observability-key.pem ec2-user@<ec2-public-ip>

# Update system
sudo yum update -y  # Amazon Linux
# OR
sudo apt update && sudo apt upgrade -y  # Ubuntu

# Install Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER

# Install Docker Compose
sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
sudo chmod +x /usr/local/bin/docker-compose

# Create directory for repository
sudo mkdir -p /opt/observability
sudo chown $USER:$USER /opt/observability

# Verify installations
docker --version
docker-compose --version
```

### Step 5: Add GitLab Variables

Add all variables listed in [GitLab CI/CD Variables](#gitlab-cicd-variables) section.

**For EC2_SSH_KEY**:
```bash
# On your local machine, copy private key contents
cat ~/.ssh/observability-key.pem | pbcopy  # macOS
cat ~/.ssh/observability-key.pem | xclip    # Linux
```

Paste entire contents into GitLab variable value field.

### Step 6: Test the Pipeline

1. Push code to `main` branch
2. Pipeline will automatically run stages 1-4 (validate, security, test, build)
3. Manually trigger deployment:
   - Go to **CI/CD > Pipelines**
   - Click on latest pipeline
   - Click ▶️ **Play** button on `deploy-infrastructure` job
   - Wait for completion
   - Click ▶️ **Play** button on `deploy-application` job
4. Verification stage runs automatically after successful deployment

## Running the Pipeline

### For Development (Feature Branches)

Pushing to any branch triggers:
- ✓ Validation
- ✓ Security scanning
- ✓ Tests
- ✓ Build

Deployment is **not triggered** - only on `main` branch.

### For Production (Main Branch)

Pushing to `main` branch triggers all stages:
1. **Automatic**: Validation, security, tests, build
2. **Manual**: Deployment (click Play button)
3. **Automatic**: Verification (health checks, integration tests)

### Manual Deployment Steps

1. Navigate to **CI/CD > Pipelines**
2. Click on the pipeline for your commit
3. In the **deploy** stage:
   - Click ▶️ on `deploy-infrastructure` (wait for completion)
   - Click ▶️ on `deploy-application`
4. Wait for **verify** stage to complete

### Viewing Results

- **Coverage Report**: Click on `python-unit-tests` job > Browse artifacts > `htmlcov/index.html`
- **Health Check**: Click on `health-check` job > View logs
- **Integration Tests**: Click on `integration-tests` job > View logs

## Pipeline Features

### Security Gates

Pipeline **blocks deployment** if:
- Critical security issues found (CVSS >= 9.0)
- High severity issues in Terraform
- Hardcoded AWS keys or private keys detected
- Known vulnerabilities in Docker images

Override: Change `allow_failure: false` to `true` in `.gitlab-ci.yml`

### Automated Testing

- Unit tests run on every commit
- 93% code coverage required (configurable)
- Integration tests run post-deployment
- Dashboard validation ensures data flow

### Environment Management

Use GitLab environments for different deployments:

```yaml
# In .gitlab-ci.yml
deploy-staging:
  extends: .deploy-infrastructure
  variables:
    CI_ENVIRONMENT_NAME: staging
  only:
    - develop

deploy-production:
  extends: .deploy-infrastructure
  variables:
    CI_ENVIRONMENT_NAME: production
  only:
    - main
```

### Scheduled Jobs

Enable scheduled pipelines for:

1. **Nightly Security Scan**
   - Go to **CI/CD > Schedules**
   - Click **New schedule**
   - Interval pattern: `0 2 * * *` (2 AM daily)
   - Target branch: `main`
   - Variables: Leave empty

2. **Weekly Cost Report**
   - Interval pattern: `0 9 * * 1` (9 AM Mondays)
   - Target branch: `main`
   - Receives AWS cost breakdown via email

## Troubleshooting

### Pipeline Fails at Security Scan

**Issue**: tfsec or checkov finds issues

**Solution**:
```bash
# Run locally to see issues
./scripts/security-scan.sh

# Fix Terraform issues
cd terraform/
tfsec . --format=default

# Fix Docker issues
trivy config Dockerfile --severity HIGH,CRITICAL
```

### Pipeline Fails at Deploy

**Issue**: SSH connection refused

**Solution**:
1. Verify EC2 instance is running
2. Check security group allows SSH from GitLab runner IP
3. Verify `EC2_SSH_KEY` variable contains correct private key
4. Test SSH manually:
   ```bash
   ssh -i ~/.ssh/key.pem ec2-user@<ec2-ip>
   ```

**Issue**: Terraform state locked

**Solution**:
```bash
# Unlock state
terraform force-unlock <lock-id>
```

### Pipeline Fails at Health Check

**Issue**: Services not responding

**Solution**:
1. SSH into EC2 instance
2. Check Docker containers:
   ```bash
   docker ps -a
   docker logs grafana
   docker logs prometheus
   ```
3. Restart services:
   ```bash
   cd /opt/observability
   docker-compose -f docker-compose.prod.yml restart
   ```

### Integration Tests Fail

**Issue**: Cannot connect to services

**Solution**:
1. Verify security group allows inbound traffic on ports:
   - 3002 (Grafana)
   - 9090 (Prometheus)
   - 3100 (Loki)
   - 9093 (Alertmanager)
   - 16686 (Jaeger)
2. Check EC2 instance public IP is correct in `EC2_HOST` variable

### Permission Denied Errors

**Issue**: rsync or SSH fails with permission denied

**Solution**:
```bash
# On EC2, ensure directory has correct ownership
sudo chown -R ec2-user:ec2-user /opt/observability
sudo chmod -R 755 /opt/observability
```

## Best Practices

1. **Always run security scan before merging**
   - Review security scan results in merge request
   - Fix critical issues before merging to main

2. **Test deployments in staging first**
   - Use separate EC2 instance for staging
   - Set `CI_ENVIRONMENT_NAME=staging` variable

3. **Monitor pipeline duration**
   - Security scan: ~3-5 minutes
   - Tests: ~2 minutes
   - Deployment: ~5-10 minutes
   - Total: ~15-20 minutes

4. **Keep secrets secure**
   - Never commit AWS keys to repository
   - Use GitLab masked variables for sensitive data
   - Rotate AWS keys every 90 days

5. **Review logs regularly**
   - Check health check logs after each deployment
   - Monitor cost reports weekly
   - Review security scan results daily

## Next Steps

After successful pipeline setup:

1. **Access Observability Stack**:
   ```
   Grafana:       http://<ec2-ip>:3002 (admin/admin)
   Prometheus:    http://<ec2-ip>:9090
   Jaeger:        http://<ec2-ip>:16686
   Alertmanager:  http://<ec2-ip>:9093
   ```

2. **Configure Alerts**:
   - Edit `prometheus/alerts.yml`
   - Commit and push to trigger deployment

3. **Add Custom Dashboards**:
   - Create dashboards in Grafana UI
   - Export JSON and add to `grafana/provisioning/dashboards/`

4. **Scale to Managed Services**:
   - Review `docs/MANAGED-SERVICES-MIGRATION.md`
   - Migrate to Amazon Managed Prometheus when >20 services

## Additional Resources

- [GitLab CI/CD Documentation](https://docs.gitlab.com/ee/ci/)
- [Terraform GitLab CI](https://docs.gitlab.com/ee/user/infrastructure/iac/)
- [Security Scanning Guide](../scripts/security-scan.sh)
- [Post-Deployment Validation](../scripts/post-deployment-health-check.sh)
- [Managed Services Migration](./MANAGED-SERVICES-MIGRATION.md)
