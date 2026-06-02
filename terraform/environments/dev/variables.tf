variable "project" { type = string }
variable "environment" { type = string }
variable "aws_region" { type = string }
variable "cost_center" { type = string; default = "platform" }

variable "vpc_cidr" { type = string }
variable "availability_zones" { type = list(string) }
variable "public_subnet_cidrs" { type = list(string) }
variable "private_subnet_cidrs" { type = list(string) }
variable "nat_gateway_count" { type = number; default = 1 }

variable "acm_certificate_arn" {
  description = "ARN of an existing ACM certificate for the ALB HTTPS listener."
  type        = string
}

variable "app_port" { type = number; default = 8080 }
variable "image_tag" { type = string; default = "latest" }
variable "task_cpu" { type = number; default = 256 }
variable "task_memory" { type = number; default = 512 }
variable "desired_count" { type = number; default = 1 }
variable "min_capacity" { type = number; default = 1 }
variable "max_capacity" { type = number; default = 4 }
variable "log_retention_days" { type = number; default = 30 }
variable "enable_container_insights" { type = bool; default = false }
variable "enable_deletion_protection" { type = bool; default = false }
