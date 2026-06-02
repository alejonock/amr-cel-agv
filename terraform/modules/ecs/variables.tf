variable "project" { type = string }
variable "environment" { type = string }
variable "aws_region" { type = string }
variable "vpc_id" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "alb_security_group_id" { type = string }
variable "target_group_arn" { type = string }
variable "alb_https_listener_arn" { type = string }
variable "task_execution_role_arn" { type = string }
variable "task_role_arn" { type = string }
variable "ecr_repository_url" { type = string }
variable "image_tag" { type = string; default = "latest" }
variable "app_port" { type = number; default = 8080 }
variable "task_cpu" { type = number; default = 256 }
variable "task_memory" { type = number; default = 512 }
variable "desired_count" { type = number; default = 1 }
variable "min_capacity" { type = number; default = 1 }
variable "max_capacity" { type = number; default = 4 }
variable "log_retention_days" { type = number; default = 30 }
variable "enable_container_insights" { type = bool; default = false }
