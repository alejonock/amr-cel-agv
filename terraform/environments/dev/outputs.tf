output "vpc_id" {
  description = "VPC ID."
  value       = module.networking.vpc_id
}

output "alb_dns_name" {
  description = "DNS name of the ALB. Point your domain's CNAME/ALIAS to this."
  value       = module.alb.alb_dns_name
}

output "ecr_repository_url" {
  description = "ECR repository URL for docker push commands."
  value       = module.ecr.repository_url
}

output "ecs_cluster_name" {
  description = "ECS cluster name."
  value       = module.ecs.cluster_name
}

output "ecs_service_name" {
  description = "ECS service name."
  value       = module.ecs.service_name
}

output "cloudwatch_log_group" {
  description = "CloudWatch log group for application logs."
  value       = module.ecs.log_group_name
}

output "dashboard_url" {
  description = "Direct link to the CloudWatch dashboard."
  value       = "https://console.aws.amazon.com/cloudwatch/home#dashboards:name=${module.observability.dashboard_name}"
}
