#!/bin/bash
# Quick deployment script for AWS production
# This script helps you deploy the observability stack step by step

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}=========================================${NC}"
echo -e "${BLUE}AWS Observability Stack Deployment${NC}"
echo -e "${BLUE}=========================================${NC}"
echo ""

# Step 1: Validate AWS setup
echo -e "${YELLOW}Step 1: Validating AWS setup...${NC}"
if [ -f "scripts/validate-aws-setup.sh" ]; then
    bash scripts/validate-aws-setup.sh
    if [ $? -ne 0 ]; then
        echo -e "${RED}Validation failed. Fix errors before continuing.${NC}"
        exit 1
    fi
else
    echo -e "${YELLOW}Warning: Validation script not found. Proceeding anyway...${NC}"
fi

echo ""
read -p "Press Enter to continue to Step 2..."

# Step 2: Create S3 bucket for Loki
echo ""
echo -e "${YELLOW}Step 2: S3 Bucket for Loki${NC}"
echo "Loki needs an S3 bucket to store logs."
echo ""
read -p "Do you want to create an S3 bucket now? (y/n): " CREATE_BUCKET

if [ "$CREATE_BUCKET" = "y" ]; then
    AWS_REGION=$(aws configure get region)
    BUCKET_NAME="loki-logs-$(aws sts get-caller-identity --query Account --output text)-$(date +%s)"
    
    echo "Creating bucket: $BUCKET_NAME in region: $AWS_REGION"
    aws s3 mb s3://$BUCKET_NAME --region $AWS_REGION
    
    echo "Enabling versioning..."
    aws s3api put-bucket-versioning \
        --bucket $BUCKET_NAME \
        --versioning-configuration Status=Enabled
    
    echo -e "${GREEN}✓ Bucket created: $BUCKET_NAME${NC}"
    echo ""
    echo "Add this to your loki-config.production.yml:"
    echo "  s3: s3://$AWS_REGION/$BUCKET_NAME"
else
    echo "Skipping S3 bucket creation. You can create it later."
fi

echo ""
read -p "Press Enter to continue to Step 3..."

# Step 3: Copy production configs
echo ""
echo -e "${YELLOW}Step 3: Preparing production configurations${NC}"
echo ""
read -p "Do you want to copy production configs over development configs? (y/n): " COPY_CONFIGS

if [ "$COPY_CONFIGS" = "y" ]; then
    # Backup existing configs
    echo "Backing up existing configs to backup/..."
    mkdir -p backup
    cp prometheus/prometheus.yml backup/prometheus.yml.bak 2>/dev/null || true
    cp loki/loki-config.yml backup/loki-config.yml.bak 2>/dev/null || true
    cp promtail/promtail-config.yml backup/promtail-config.yml.bak 2>/dev/null || true
    cp grafana/provisioning/datasources/datasources.yml backup/datasources.yml.bak 2>/dev/null || true
    cp alertmanager/alertmanager.yml backup/alertmanager.yml.bak 2>/dev/null || true
    
    # Note: Don't auto-copy production configs - they need manual editing
    echo -e "${YELLOW}NOTE: Production config files are available as .production.yml${NC}"
    echo "Before deploying, you should:"
    echo "1. Edit prometheus.production.yml with your AWS region and cluster"
    echo "2. Edit loki-config.production.yml with your S3 bucket"
    echo "3. Edit promtail-config.production.yml with your CloudWatch log groups"
    echo "4. Edit alertmanager.production.yml with your Slack/email settings"
    echo "5. Edit datasources.production.yml if using external services"
    echo ""
    echo "Then copy them over when ready for deployment."
else
    echo "Skipping config copy. You can do this manually later."
fi

echo ""
read -p "Press Enter to continue to Step 4..."

# Step 4: Terraform deployment
echo ""
echo -e "${YELLOW}Step 4: Terraform Infrastructure Deployment${NC}"
echo ""

if [ ! -f "terraform/terraform.tfvars" ]; then
    echo -e "${RED}Error: terraform/terraform.tfvars not found${NC}"
    echo "Create it from the example:"
    echo "  cp terraform/terraform.tfvars.example terraform/terraform.tfvars"
    echo "  # Edit with your values"
    echo "  vim terraform/terraform.tfvars"
    exit 1
fi

cd terraform/

echo "Initializing Terraform..."
terraform init

echo ""
echo "Validating Terraform configuration..."
terraform validate

echo ""
echo "Planning infrastructure changes..."
terraform plan

echo ""
read -p "Do you want to apply this Terraform plan? (yes/no): " APPLY_TF

if [ "$APPLY_TF" = "yes" ]; then
    terraform apply -auto-approve
    
    echo ""
    echo -e "${GREEN}✓ Infrastructure deployed!${NC}"
    echo ""
    
    # Get outputs
    EC2_IP=$(terraform output -raw observability_host_public_ip 2>/dev/null || echo "Not available")
    
    if [ "$EC2_IP" != "Not available" ]; then
        echo "EC2 Host IP: $EC2_IP"
        echo ""
        echo "Save this information:"
        echo "  Grafana URL: http://$EC2_IP"
        echo "  SSH command: ssh -i ~/.ssh/YOUR_KEY.pem ec2-user@$EC2_IP"
    fi
else
    echo "Skipping Terraform apply. You can run it later with:"
    echo "  cd terraform && terraform apply"
    exit 0
fi

cd ..

echo ""
read -p "Press Enter to continue to Step 5..."

# Step 5: Deploy monitoring stack to EC2
echo ""
echo -e "${YELLOW}Step 5: Deploy Monitoring Stack to EC2${NC}"
echo ""

if [ "$EC2_IP" != "Not available" ]; then
    echo "EC2 instance is ready at: $EC2_IP"
    echo ""
    echo "To deploy the monitoring stack:"
    echo ""
    echo "1. SSH to the instance:"
    echo "   ssh -i ~/.ssh/YOUR_KEY.pem ec2-user@$EC2_IP"
    echo ""
    echo "2. Clone this repository (if not already done):"
    echo "   git clone YOUR_REPO_URL /opt/observability"
    echo ""
    echo "3. Start the stack:"
    echo "   cd /opt/observability"
    echo "   docker compose -f docker-compose.prod.yml up -d"
    echo ""
    echo "4. Check status:"
    echo "   docker compose -f docker-compose.prod.yml ps"
    echo ""
    echo "5. Access Grafana:"
    echo "   http://$EC2_IP (admin/admin)"
else
    echo "EC2 IP not available. Check Terraform outputs."
fi

echo ""
echo -e "${BLUE}=========================================${NC}"
echo -e "${GREEN}Deployment script completed!${NC}"
echo -e "${BLUE}=========================================${NC}"
echo ""
echo "Next steps:"
echo "1. SSH to your EC2 instance"
echo "2. Deploy the monitoring stack"
echo "3. Configure your ECS services to expose metrics"
echo "4. Check Grafana dashboards"
echo ""
echo "For detailed instructions, see MIGRATION-GUIDE.md"
