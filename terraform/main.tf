provider "aws" {
  region = var.aws_region
}

# ECS Cluster
resource "aws_ecs_cluster" "monitoring_cluster" {
  name = var.cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name = var.cluster_name
  }
}

# ---------------------------------------------
# EC2 HOST FOR DASHBOARD (NON-LOCAL EXECUTION)
# ---------------------------------------------

# Security group for the EC2 host that will run docker-compose.prod.yml
resource "aws_security_group" "observability_host_sg" {
  name        = "${var.cluster_name}-observability-host"
  description = "Allow limited inbound access for Grafana and SSH"
  vpc_id      = var.vpc_id

  # Allow HTTP (Grafana) - restrict to your office IP/CIDR in production
  ingress {
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = var.allowed_cidrs
  }

  # SSH for maintenance (restrict to your IP only)
  ingress {
    protocol    = "tcp"
    from_port   = 22
    to_port     = 22
    cidr_blocks = var.allowed_ssh_cidrs
  }

  # Restrict egress to necessary services only
  egress {
    description = "HTTPS for package downloads and API calls"
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP for package downloads"
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "DNS resolution"
    protocol    = "udp"
    from_port   = 53
    to_port     = 53
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${var.cluster_name}-observability-host"
    Environment = var.environment
  }
}

data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

resource "aws_instance" "observability_host" {
  ami                         = data.aws_ami.amazon_linux_2.id
  instance_type               = var.host_instance_type
  subnet_id                   = var.host_subnet_id
  vpc_security_group_ids      = [aws_security_group.observability_host_sg.id]
  associate_public_ip_address = true
  key_name                    = var.ssh_key_name

  # Enable termination protection
  disable_api_termination = true

  # Enable IMDSv2 (Instance Metadata Service v2)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Enforce IMDSv2
    http_put_response_hop_limit = 1
  }

  # Enable EBS encryption
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 30
  }

  user_data = <<-EOF
              #!/bin/bash
              set -euxo pipefail
              amazon-linux-extras install docker -y || yum install -y docker
              systemctl enable docker && systemctl start docker
              curl -fsSL https://github.com/docker/compose/releases/download/v2.27.0/docker-compose-linux-x86_64 -o /usr/local/bin/docker-compose
              chmod +x /usr/local/bin/docker-compose
              mkdir -p /opt/observability
              cd /opt/observability
              # Placeholder: Git pull your repo (requires deploy key or token)
              # TODO: Replace with your GitLab repo clone URL
              # yum install -y git
              # git clone https://<token>@gitlab.com/your-group/dashboard.git .
              # For first boot, write a minimal compose file and run (replace with real deployment via CI)
              cat >/opt/observability/first-boot.sh <<'EOS'
              #!/usr/bin/env bash
              set -e
              if [ -f docker-compose.prod.yml ]; then
                docker compose -f docker-compose.prod.yml up -d
              elif [ -f docker-compose.yml ]; then
                docker compose up -d
              fi
              EOS
              chmod +x /opt/observability/first-boot.sh
              /opt/observability/first-boot.sh || true
              EOF

  tags = {
    Name = "${var.cluster_name}-observability-host"
  }
}

# TODO: If you already have an ECS cluster, reference it via data source instead of creating a new one.
# data "aws_ecs_cluster" "existing" {
#   cluster_name = var.cluster_name
# }

# IAM Role for ECS Task Execution
resource "aws_iam_role" "ecs_task_execution_role" {
  name = "${var.cluster_name}-task-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}

# Attach the ECS Task Execution Role Policy
resource "aws_iam_role_policy_attachment" "ecs_task_execution_role_policy" {
  role       = aws_iam_role.ecs_task_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# CloudWatch Log Group for ECS Tasks
resource "aws_cloudwatch_log_group" "ecs_logs" {
  name              = "/ecs/${var.cluster_name}"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.cloudwatch_logs.arn
}

# KMS Key for CloudWatch Logs encryption
resource "aws_kms_key" "cloudwatch_logs" {
  description             = "KMS key for CloudWatch Logs encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = {
    Name        = "${var.cluster_name}-cloudwatch-logs-key"
    Environment = var.environment
  }
}

resource "aws_kms_alias" "cloudwatch_logs" {
  name          = "alias/${var.cluster_name}-cloudwatch-logs"
  target_key_id = aws_kms_key.cloudwatch_logs.key_id
}

# TODO: If using existing VPC/security groups, pass their IDs via variables; do not recreate.

# Security Group for ECS Tasks
resource "aws_security_group" "ecs_tasks" {
  name        = "${var.cluster_name}-ecs-tasks"
  description = "Allow inbound traffic to ECS tasks"
  vpc_id      = var.vpc_id

  # Restrict to VPC CIDR instead of 0.0.0.0/0
  ingress {
    description = "HTTP from VPC"
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = [var.vpc_cidr]
  }

  # Restrict egress to necessary services
  egress {
    description = "HTTPS outbound"
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP outbound"
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${var.cluster_name}-ecs-tasks"
    Environment = var.environment
  }
}

# ECS Task Definition for a sample service
resource "aws_ecs_task_definition" "sample_service" {
  family                   = "${var.cluster_name}-sample-service"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_task_execution_role.arn

  container_definitions = jsonencode([
    {
      name      = "sample-service"
      image     = "nginx:latest" # TODO: replace with your application image (ECR URI)
      essential = true
      portMappings = [
        {
          containerPort = 80
          hostPort      = 80
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_logs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "sample-service" # TODO: update stream prefix per service
        }
      }
    }
  ])
}

# ECS Service
resource "aws_ecs_service" "sample_service" {
  name            = "sample-service"
  cluster         = aws_ecs_cluster.monitoring_cluster.id
  task_definition = aws_ecs_task_definition.sample_service.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.subnet_ids                    # TODO: set to private subnets for production
    security_groups  = [aws_security_group.ecs_tasks.id] # TODO: replace with existing SGs if managed elsewhere
    assign_public_ip = true
  }
}