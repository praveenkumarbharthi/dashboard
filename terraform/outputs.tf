output "observability_host_public_ip" {
  description = "Public IP of the EC2 host running the monitoring stack"
  value       = aws_instance.observability_host.public_ip
}

output "observability_host_security_group_id" {
  description = "Security group ID for the observability EC2 host"
  value       = aws_security_group.observability_host_sg.id
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = aws_ecs_cluster.monitoring_cluster.name
}

output "ecs_cluster_arn" {
  description = "ARN of the ECS cluster"
  value       = aws_ecs_cluster.monitoring_cluster.arn
}

output "ecs_tasks_security_group_id" {
  description = "Security group ID for ECS tasks"
  value       = aws_security_group.ecs_tasks.id
}

output "cloudwatch_log_group_name" {
  description = "CloudWatch log group name used by ECS tasks"
  value       = aws_cloudwatch_log_group.ecs_logs.name
}