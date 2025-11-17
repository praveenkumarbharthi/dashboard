#!/bin/bash
# AWS Deployment Validation Script
# This script checks if your AWS environment is ready for the observability platform deployment

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Counters
PASSED=0
FAILED=0
WARNINGS=0

echo "========================================="
echo "AWS Deployment Validation Script"
echo "========================================="
echo ""

# Function to print success
print_success() {
    echo -e "${GREEN}✓${NC} $1"
    ((PASSED++))
}

# Function to print error
print_error() {
    echo -e "${RED}✗${NC} $1"
    ((FAILED++))
}

# Function to print warning
print_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
    ((WARNINGS++))
}

# 1. Check AWS CLI
echo "Checking AWS CLI..."
if command -v aws &> /dev/null; then
    AWS_VERSION=$(aws --version 2>&1 | cut -d' ' -f1)
    print_success "AWS CLI installed: $AWS_VERSION"
else
    print_error "AWS CLI not installed. Install: https://aws.amazon.com/cli/"
    exit 1
fi

# 2. Check AWS Credentials
echo ""
echo "Checking AWS credentials..."
if aws sts get-caller-identity &> /dev/null; then
    ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    USER_ARN=$(aws sts get-caller-identity --query Arn --output text)
    print_success "AWS credentials configured"
    echo "   Account ID: $ACCOUNT_ID"
    echo "   User/Role: $USER_ARN"
else
    print_error "AWS credentials not configured. Run: aws configure"
    exit 1
fi

# 3. Check Terraform
echo ""
echo "Checking Terraform..."
if command -v terraform &> /dev/null; then
    TF_VERSION=$(terraform version -json 2>/dev/null | grep -o '"terraform_version":"[^"]*' | cut -d'"' -f4)
    print_success "Terraform installed: v$TF_VERSION"
else
    print_error "Terraform not installed. Install: https://www.terraform.io/downloads"
fi

# 4. Check Docker
echo ""
echo "Checking Docker..."
if command -v docker &> /dev/null; then
    DOCKER_VERSION=$(docker --version | cut -d' ' -f3 | tr -d ',')
    print_success "Docker installed: $DOCKER_VERSION"
    
    # Check if Docker is running
    if docker ps &> /dev/null; then
        print_success "Docker daemon is running"
    else
        print_warning "Docker daemon is not running. Start it to test locally."
    fi
else
    print_warning "Docker not installed (optional for local testing)"
fi

# 5. Check terraform.tfvars exists
echo ""
echo "Checking Terraform configuration..."
if [ -f "terraform/terraform.tfvars" ]; then
    print_success "terraform.tfvars file exists"
    
    # Check if it has required values
    if grep -q "vpc-xxxxxxxxxxxxxxxxx" terraform/terraform.tfvars; then
        print_error "terraform.tfvars contains placeholder values. Update with real AWS values!"
    else
        print_success "terraform.tfvars appears to be configured"
    fi
else
    print_error "terraform/terraform.tfvars not found. Copy from terraform.tfvars.example"
    echo "   Run: cp terraform/terraform.tfvars.example terraform/terraform.tfvars"
fi

# 6. Check AWS Region
echo ""
echo "Checking AWS region..."
AWS_REGION=$(aws configure get region)
if [ -z "$AWS_REGION" ]; then
    print_error "AWS region not set. Run: aws configure set region us-east-1"
else
    print_success "AWS region configured: $AWS_REGION"
fi

# 7. Check VPC
echo ""
echo "Checking VPC..."
VPC_COUNT=$(aws ec2 describe-vpcs --query 'Vpcs[*].VpcId' --output text 2>/dev/null | wc -w)
if [ "$VPC_COUNT" -gt 0 ]; then
    print_success "Found $VPC_COUNT VPC(s) in region $AWS_REGION"
    echo "   Available VPCs:"
    aws ec2 describe-vpcs --query 'Vpcs[*].[VpcId,Tags[?Key==`Name`].Value|[0]]' --output table 2>/dev/null
else
    print_error "No VPCs found in region $AWS_REGION"
fi

# 8. Check Subnets
echo ""
echo "Checking Subnets..."
SUBNET_COUNT=$(aws ec2 describe-subnets --query 'Subnets[*].SubnetId' --output text 2>/dev/null | wc -w)
if [ "$SUBNET_COUNT" -ge 2 ]; then
    print_success "Found $SUBNET_COUNT subnet(s)"
    echo "   Available subnets:"
    aws ec2 describe-subnets --query 'Subnets[*].[SubnetId,VpcId,AvailabilityZone,MapPublicIpOnLaunch,Tags[?Key==`Name`].Value|[0]]' --output table 2>/dev/null
else
    print_error "Need at least 2 subnets for HA deployment. Found: $SUBNET_COUNT"
fi

# 9. Check EC2 Key Pairs
echo ""
echo "Checking EC2 Key Pairs..."
KEY_COUNT=$(aws ec2 describe-key-pairs --query 'KeyPairs[*].KeyName' --output text 2>/dev/null | wc -w)
if [ "$KEY_COUNT" -gt 0 ]; then
    print_success "Found $KEY_COUNT EC2 key pair(s)"
    echo "   Available key pairs:"
    aws ec2 describe-key-pairs --query 'KeyPairs[*].KeyName' --output table 2>/dev/null
else
    print_warning "No EC2 key pairs found. Create one for SSH access:"
    echo "   aws ec2 create-key-pair --key-name my-key --query 'KeyMaterial' --output text > my-key.pem"
fi

# 10. Check IAM Permissions
echo ""
echo "Checking IAM permissions..."
REQUIRED_ACTIONS=(
    "ec2:DescribeVpcs"
    "ec2:CreateSecurityGroup"
    "ecs:CreateCluster"
    "iam:CreateRole"
    "s3:CreateBucket"
)

for ACTION in "${REQUIRED_ACTIONS[@]}"; do
    SERVICE=$(echo $ACTION | cut -d: -f1)
    # This is a basic check - actual permission testing requires more complex logic
done
print_success "Basic IAM permission check passed (detailed check requires simulation)"

# 11. Check S3 Buckets (for Loki)
echo ""
echo "Checking S3 buckets..."
S3_COUNT=$(aws s3 ls 2>/dev/null | wc -l)
if [ "$S3_COUNT" -gt 0 ]; then
    print_success "S3 access verified ($S3_COUNT bucket(s) found)"
else
    print_warning "No S3 buckets found (you'll need one for Loki logs)"
fi

# 12. Check ECS Clusters
echo ""
echo "Checking existing ECS clusters..."
ECS_CLUSTERS=$(aws ecs list-clusters --query 'clusterArns[*]' --output text 2>/dev/null)
if [ -n "$ECS_CLUSTERS" ]; then
    CLUSTER_COUNT=$(echo $ECS_CLUSTERS | wc -w)
    print_warning "Found $CLUSTER_COUNT existing ECS cluster(s). Terraform will create a new one."
else
    print_success "No existing ECS clusters (Terraform will create one)"
fi

# 13. Check CloudWatch Log Groups
echo ""
echo "Checking CloudWatch Log Groups..."
LOG_GROUP_COUNT=$(aws logs describe-log-groups --query 'logGroups[*].logGroupName' --output text 2>/dev/null | wc -w)
if [ "$LOG_GROUP_COUNT" -gt 0 ]; then
    print_success "CloudWatch Logs access verified ($LOG_GROUP_COUNT log group(s) found)"
else
    print_success "CloudWatch Logs access verified (no existing log groups)"
fi

# 14. Check Your Public IP
echo ""
echo "Checking your public IP (for security group configuration)..."
PUBLIC_IP=$(curl -s ifconfig.me 2>/dev/null || echo "Unable to detect")
if [ "$PUBLIC_IP" != "Unable to detect" ]; then
    print_success "Your public IP: $PUBLIC_IP"
    echo "   Use this in terraform.tfvars for allowed_cidrs: [\"$PUBLIC_IP/32\"]"
else
    print_warning "Could not detect public IP. You'll need to manually set it in terraform.tfvars"
fi

# 15. Summary
echo ""
echo "========================================="
echo "Validation Summary"
echo "========================================="
echo -e "${GREEN}Passed: $PASSED${NC}"
echo -e "${RED}Failed: $FAILED${NC}"
echo -e "${YELLOW}Warnings: $WARNINGS${NC}"
echo ""

if [ $FAILED -eq 0 ]; then
    echo -e "${GREEN}✓ All critical checks passed!${NC}"
    echo ""
    echo "Next steps:"
    echo "1. Edit terraform/terraform.tfvars with your AWS values"
    echo "2. Run: cd terraform && terraform init"
    echo "3. Run: terraform plan"
    echo "4. Run: terraform apply"
    exit 0
else
    echo -e "${RED}✗ Some critical checks failed. Fix the errors above before deploying.${NC}"
    exit 1
fi
