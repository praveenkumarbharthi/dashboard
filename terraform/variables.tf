variable "aws_region" {
  description = "The AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-\d$", var.aws_region))
    error_message = "aws_region must be a valid AWS region (e.g., us-east-1)."
  }
}

variable "cluster_name" {
  description = "Name of the ECS cluster"
  type        = string
  default     = "ecs-monitoring-cluster"
  validation {
    condition     = length(var.cluster_name) > 0
    error_message = "cluster_name must not be empty."
  }
}

variable "vpc_id" {
  description = "ID of the VPC where resources will be deployed"
  type        = string
  validation {
    condition     = can(regex("^vpc-[a-z0-9]+$", var.vpc_id))
    error_message = "vpc_id must look like 'vpc-xxxxxxxx'."
  }
}

variable "subnet_ids" {
  description = "List of subnet IDs where ECS tasks will be deployed"
  type        = list(string)
  validation {
    condition     = length(var.subnet_ids) >= 2 && alltrue([for s in var.subnet_ids : can(regex("^subnet-[a-z0-9]+$", s))])
    error_message = "Provide at least two valid subnet IDs (e.g., subnet-xxxxxxxx)."
  }
}

# Variables for observability EC2 host
variable "host_subnet_id" {
  description = "Subnet ID for the EC2 host running dashboards"
  type        = string
  validation {
    condition     = can(regex("^subnet-[a-z0-9]+$", var.host_subnet_id))
    error_message = "host_subnet_id must look like 'subnet-xxxxxxxx'."
  }
}

variable "host_instance_type" {
  description = "EC2 instance type for the observability host"
  type        = string
  default     = "t3.small"
}

variable "ssh_key_name" {
  description = "Existing EC2 key pair name for SSH access"
  type        = string
  validation {
    condition     = length(var.ssh_key_name) > 0
    error_message = "ssh_key_name must be the name of an existing EC2 key pair."
  }
}

variable "allowed_cidrs" {
  description = "CIDR blocks allowed to access Grafana HTTP"
  type        = list(string)
  default     = ["0.0.0.0/0"]
  validation {
    condition     = alltrue([for c in var.allowed_cidrs : can(regex("^((25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)(\.(?1)){3}/(3[0-2]|[12]?[0-9]))$", c))])
    error_message = "allowed_cidrs must be valid CIDR blocks (e.g., '203.0.113.10/32')."
  }
  validation {
    condition     = alltrue([for c in var.allowed_cidrs : c != "0.0.0.0/0"]) || length(var.allowed_cidrs) == 0
    error_message = "Do not use 0.0.0.0/0 in production. Restrict Grafana access to your IP/CIDR."
  }
}

variable "allowed_ssh_cidrs" {
  description = "CIDR blocks allowed to access SSH"
  type        = list(string)
  default     = ["0.0.0.0/0"]
  validation {
    condition     = alltrue([for c in var.allowed_ssh_cidrs : can(regex("^((25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)(\.(?1)){3}/(3[0-2]|[12]?[0-9]))$", c))])
    error_message = "allowed_ssh_cidrs must be valid CIDR blocks (e.g., '203.0.113.10/32')."
  }
  validation {
    condition     = alltrue([for c in var.allowed_ssh_cidrs : c != "0.0.0.0/0"]) || length(var.allowed_ssh_cidrs) == 0
    error_message = "Do not use 0.0.0.0/0 for SSH. Restrict SSH to your IP/CIDR or use SSM Session Manager."
  }
}

variable "common_tags" {
  description = "Map of common tags applied to all resources"
  type        = map(string)
  default     = {}
}