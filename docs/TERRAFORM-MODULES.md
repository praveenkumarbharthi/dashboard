# Terraform Modules Structure

Enterprise-grade Terraform organization with reusable modules, multi-environment support, and Sentinel policies.

---

## Directory Structure

```
terraform/
├── environments/
│   ├── dev/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── terraform.tfvars
│   │   └── backend.tf
│   ├── staging/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── terraform.tfvars
│   │   └── backend.tf
│   └── prod/
│       ├── main.tf
│       ├── variables.tf
│       ├── terraform.tfvars
│       └── backend.tf
├── modules/
│   ├── networking/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── README.md
│   ├── ecs-cluster/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── README.md
│   ├── observability/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── README.md
│   ├── security/
│   │   ├── main.tf           # (already created)
│   │   ├── variables.tf      # (already created)
│   │   └── outputs.tf        # (already created)
│   └── monitoring/
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       └── README.md
├── policies/                  # Sentinel policies
│   ├── cost-control.sentinel
│   ├── security-compliance.sentinel
│   └── resource-tagging.sentinel
└── scripts/
    ├── init-environment.sh
    ├── plan-all.sh
    └── apply-with-approval.sh
```

---

## Production Environment Configuration

Create `terraform/environments/prod/main.tf`:

```hcl
terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }

  backend "s3" {
    bucket         = "your-terraform-state-prod"
    key            = "observability/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = "production"
      Project     = "observability-platform"
      ManagedBy   = "Terraform"
      CostCenter  = "engineering"
    }
  }
}

# Networking Module
module "networking" {
  source = "../../modules/networking"

  project_name = var.project_name
  environment  = "prod"
  vpc_cidr     = "10.0.0.0/16"
  
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
  
  public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnet_cidrs = ["10.0.11.0/24", "10.0.12.0/24", "10.0.13.0/24"]
  
  enable_nat_gateway     = true
  single_nat_gateway     = false  # Multi-AZ for production
  enable_dns_hostnames   = true
  enable_dns_support     = true
  enable_flow_logs       = true
}

# ECS Cluster Module
module "ecs_cluster" {
  source = "../../modules/ecs-cluster"

  cluster_name           = "${var.project_name}-cluster"
  enable_container_insights = true
  
  vpc_id             = module.networking.vpc_id
  private_subnet_ids = module.networking.private_subnet_ids
  
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]
  
  default_capacity_provider_strategy = [
    {
      capacity_provider = "FARGATE"
      weight            = 1
      base              = 2
    },
    {
      capacity_provider = "FARGATE_SPOT"
      weight            = 4
      base              = 0
    }
  ]
}

# Observability Stack Module
module "observability" {
  source = "../../modules/observability"

  project_name = var.project_name
  environment  = "prod"
  
  vpc_id              = module.networking.vpc_id
  private_subnet_id   = module.networking.private_subnet_ids[0]
  
  instance_type = "t3a.medium"
  
  ecs_cluster_name = module.ecs_cluster.cluster_name
  
  # Data retention
  prometheus_retention_days = 15
  loki_retention_days      = 31
  jaeger_retention_days    = 7
  
  # Storage
  loki_s3_bucket = "${var.project_name}-loki-prod-${data.aws_caller_identity.current.account_id}"
  
  enable_high_availability = true
  enable_backup           = true
}

# Security Module
module "security" {
  source = "../../modules/security"

  project_name = var.project_name
  environment  = "prod"
  
  aws_region = var.aws_region
  vpc_id     = module.networking.vpc_id
  vpc_cidr   = module.networking.vpc_cidr
  
  public_subnet_ids         = module.networking.public_subnet_ids
  private_subnet_ids        = module.networking.private_subnet_ids
  private_route_table_ids   = module.networking.private_route_table_ids
  
  observability_instance_id = module.observability.instance_id
  
  domain_name      = var.domain_name
  route53_zone_id  = var.route53_zone_id
  
  enable_deletion_protection = true
  allowed_countries         = ["US", "CA", "GB", "DE", "FR", "IN", "AU"]
}

# Monitoring & Alerting Module
module "monitoring" {
  source = "../../modules/monitoring"

  project_name = var.project_name
  environment  = "prod"
  
  alarm_email          = var.alarm_email
  slack_webhook_url    = var.slack_webhook_url
  pagerduty_service_key = var.pagerduty_service_key
  
  enable_cost_anomaly_detection = true
  enable_security_hub           = true
  enable_guardduty              = true
}

data "aws_caller_identity" "current" {}
```

---

## Networking Module

Create `terraform/modules/networking/main.tf`:

```hcl
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = var.enable_dns_hostnames
  enable_dns_support   = var.enable_dns_support

  tags = {
    Name        = "${var.project_name}-vpc"
    Environment = var.environment
  }
}

resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name        = "${var.project_name}-public-subnet-${count.index + 1}"
    Environment = var.environment
    Type        = "public"
  }
}

resource "aws_subnet" "private" {
  count = length(var.private_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = {
    Name        = "${var.project_name}-private-subnet-${count.index + 1}"
    Environment = var.environment
    Type        = "private"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name        = "${var.project_name}-igw"
    Environment = var.environment
  }
}

resource "aws_eip" "nat" {
  count  = var.enable_nat_gateway ? (var.single_nat_gateway ? 1 : length(var.availability_zones)) : 0
  domain = "vpc"

  tags = {
    Name        = "${var.project_name}-nat-eip-${count.index + 1}"
    Environment = var.environment
  }
}

resource "aws_nat_gateway" "main" {
  count = var.enable_nat_gateway ? (var.single_nat_gateway ? 1 : length(var.availability_zones)) : 0

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = {
    Name        = "${var.project_name}-nat-${count.index + 1}"
    Environment = var.environment
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name        = "${var.project_name}-public-rt"
    Environment = var.environment
  }
}

resource "aws_route_table" "private" {
  count  = length(var.private_subnet_cidrs)
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = var.single_nat_gateway ? aws_nat_gateway.main[0].id : aws_nat_gateway.main[count.index].id
  }

  tags = {
    Name        = "${var.project_name}-private-rt-${count.index + 1}"
    Environment = var.environment
  }
}

resource "aws_route_table_association" "public" {
  count = length(var.public_subnet_cidrs)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  count = length(var.private_subnet_cidrs)

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}

# VPC Flow Logs
resource "aws_flow_log" "main" {
  count = var.enable_flow_logs ? 1 : 0

  iam_role_arn    = aws_iam_role.flow_log[0].arn
  log_destination = aws_cloudwatch_log_group.flow_log[0].arn
  traffic_type    = "ALL"
  vpc_id          = aws_vpc.main.id

  tags = {
    Name        = "${var.project_name}-flow-log"
    Environment = var.environment
  }
}

resource "aws_cloudwatch_log_group" "flow_log" {
  count = var.enable_flow_logs ? 1 : 0

  name              = "/aws/vpc/${var.project_name}-flow-logs"
  retention_in_days = 30

  tags = {
    Name        = "${var.project_name}-flow-logs"
    Environment = var.environment
  }
}

resource "aws_iam_role" "flow_log" {
  count = var.enable_flow_logs ? 1 : 0

  name = "${var.project_name}-flow-log-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "flow_log" {
  count = var.enable_flow_logs ? 1 : 0

  name = "${var.project_name}-flow-log-policy"
  role = aws_iam_role.flow_log[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Effect   = "Allow"
        Resource = "*"
      }
    ]
  })
}
```

Create `terraform/modules/networking/outputs.tf`:

```hcl
output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = aws_vpc.main.cidr_block
}

output "public_subnet_ids" {
  description = "List of public subnet IDs"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "List of private subnet IDs"
  value       = aws_subnet.private[*].id
}

output "private_route_table_ids" {
  description = "List of private route table IDs"
  value       = aws_route_table.private[*].id
}

output "nat_gateway_ids" {
  description = "List of NAT Gateway IDs"
  value       = aws_nat_gateway.main[*].id
}

output "internet_gateway_id" {
  description = "Internet Gateway ID"
  value       = aws_internet_gateway.main.id
}
```

---

## Sentinel Policies

Create `terraform/policies/cost-control.sentinel`:

```hcl
import "tfplan/v2" as tfplan
import "decimal"

# Maximum monthly cost allowed
max_monthly_cost = 1000.00

# Calculate estimated monthly cost
estimated_cost = decimal.new(0)

for tfplan.resource_changes as _, rc {
  if rc.change.actions contains "create" or rc.change.actions contains "update" {
    # Add cost calculation logic here
    # This is a simplified example
    if rc.type == "aws_instance" {
      instance_type = rc.change.after.instance_type
      
      # Rough cost estimates (USD/month)
      instance_costs = {
        "t3a.micro":  7,
        "t3a.small":  15,
        "t3a.medium": 30,
        "t3a.large":  60,
        "t3a.xlarge": 120,
      }
      
      if instance_costs[instance_type] else 0 as cost {
        estimated_cost = estimated_cost.add(decimal.new(cost))
      }
    }
  }
}

main = rule {
  estimated_cost.lte(decimal.new(max_monthly_cost))
}
```

Create `terraform/policies/security-compliance.sentinel`:

```hcl
import "tfplan/v2" as tfplan

# Require encryption for all S3 buckets
s3_encryption_required = rule {
  all tfplan.resource_changes as _, rc {
    rc.type is not "aws_s3_bucket" or
    (rc.change.after.server_side_encryption_configuration else null) is not null
  }
}

# Require versioning for S3 buckets
s3_versioning_required = rule {
  all tfplan.resource_changes as _, rc {
    rc.type is not "aws_s3_bucket_versioning" or
    rc.change.after.versioning_configuration[0].status is "Enabled"
  }
}

# Block public access for S3 buckets
s3_block_public_access = rule {
  all tfplan.resource_changes as _, rc {
    rc.type is not "aws_s3_bucket_public_access_block" or
    (
      rc.change.after.block_public_acls is true and
      rc.change.after.block_public_policy is true and
      rc.change.after.ignore_public_acls is true and
      rc.change.after.restrict_public_buckets is true
    )
  }
}

# Require IMDSv2 for EC2 instances
ec2_imdsv2_required = rule {
  all tfplan.resource_changes as _, rc {
    rc.type is not "aws_instance" or
    rc.change.after.metadata_options[0].http_tokens is "required"
  }
}

# Require encryption for EBS volumes
ebs_encryption_required = rule {
  all tfplan.resource_changes as _, rc {
    rc.type is not "aws_instance" or
    (rc.change.after.root_block_device else [null])[0].encrypted is true
  }
}

main = rule {
  s3_encryption_required and
  s3_versioning_required and
  s3_block_public_access and
  ec2_imdsv2_required and
  ebs_encryption_required
}
```

Create `terraform/policies/resource-tagging.sentinel`:

```hcl
import "tfplan/v2" as tfplan

# Required tags for all resources
required_tags = [
  "Environment",
  "Project",
  "ManagedBy",
  "CostCenter",
]

# Resources that must have tags
taggable_resources = [
  "aws_instance",
  "aws_vpc",
  "aws_subnet",
  "aws_s3_bucket",
  "aws_lb",
  "aws_ecs_cluster",
]

# Check if resource has all required tags
resource_has_required_tags = func(resource) {
  tags = resource.change.after.tags else {}
  
  for required_tags as tag {
    if tag not in keys(tags) {
      return false
    }
  }
  
  return true
}

main = rule {
  all tfplan.resource_changes as _, rc {
    rc.type not in taggable_resources or
    resource_has_required_tags(rc)
  }
}
```

---

## Environment Scripts

Create `terraform/scripts/init-environment.sh`:

```bash
#!/bin/bash
set -e

ENVIRONMENT=$1

if [ -z "$ENVIRONMENT" ]; then
  echo "Usage: $0 <environment>"
  echo "Example: $0 prod"
  exit 1
fi

cd "environments/$ENVIRONMENT"

echo "Initializing Terraform for $ENVIRONMENT environment..."
terraform init -upgrade

echo "Validating configuration..."
terraform validate

echo "Planning changes..."
terraform plan -out=tfplan

echo ""
echo "Review the plan above. To apply:"
echo "  terraform apply tfplan"
```

Make executable:
```bash
chmod +x terraform/scripts/init-environment.sh
```

---

## Usage Guide

### Initialize Environment

```bash
# Development
cd terraform/environments/dev
terraform init

# Production
cd terraform/environments/prod
terraform init
```

### Plan Changes

```bash
# With Sentinel validation (Terraform Cloud/Enterprise)
terraform plan -out=tfplan

# The plan will automatically run Sentinel policies
```

### Apply Changes

```bash
# Review plan first
terraform plan -out=tfplan

# Apply with approval
terraform apply tfplan
```

### Manage Multiple Environments

```bash
# Script to plan all environments
for env in dev staging prod; do
  echo "Planning $env..."
  cd terraform/environments/$env
  terraform plan -out=tfplan
  cd ../../..
done
```

---

## State Management

Each environment has its own state file in S3:

```
s3://your-terraform-state-prod/
  └── observability/
      └── terraform.tfstate

s3://your-terraform-state-staging/
  └── observability/
      └── terraform.tfstate

s3://your-terraform-state-dev/
  └── observability/
      └── terraform.tfstate
```

State locking via DynamoDB prevents concurrent modifications.

---

## Benefits

1. **Modularity**: Reusable components across environments
2. **Consistency**: Same configuration structure for all environments
3. **Safety**: Sentinel policies enforce compliance
4. **Scalability**: Easy to add new environments
5. **Maintainability**: Clear separation of concerns

---

## References

- [Terraform Module Documentation](https://www.terraform.io/docs/modules/index.html)
- [Sentinel Policy Documentation](https://docs.hashicorp.com/sentinel/)
- [Terraform Best Practices](https://www.terraform-best-practices.com/)
