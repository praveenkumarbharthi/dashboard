# Security Module Variables

variable "project_name" {
  description = "Project name for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "prod"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs for ALB"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for VPC endpoints"
  type        = list(string)
}

variable "private_route_table_ids" {
  description = "List of private route table IDs for S3 gateway endpoint"
  type        = list(string)
}

variable "observability_instance_id" {
  description = "EC2 instance ID running observability stack"
  type        = string
}

variable "domain_name" {
  description = "Domain name for ACM certificate (e.g., observability.example.com)"
  type        = string
}

variable "route53_zone_id" {
  description = "Route53 hosted zone ID for domain validation"
  type        = string
}

variable "enable_deletion_protection" {
  description = "Enable deletion protection for ALB"
  type        = bool
  default     = true
}

variable "allowed_countries" {
  description = "List of allowed country codes for WAF geo-blocking (ISO 3166-1 alpha-2)"
  type        = list(string)
  default     = ["US", "CA", "GB", "DE", "FR", "IN", "AU"]
}
