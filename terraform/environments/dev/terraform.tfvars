# =============================================================================
# environments/dev/terraform.tfvars
#
# Environment-specific configuration for dev.
# DO NOT commit secrets or sensitive values to this file. Use Secrets Manager
# or CI/CD pipeline environment variables instead.
# =============================================================================

project     = "hello-platform"
environment = "dev"
aws_region  = "us-east-1"
cost_center = "platform-engineering"

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------
vpc_cidr = "10.10.0.0/16"

availability_zones = ["us-east-1a", "us-east-1b"]

public_subnet_cidrs = [
  "10.10.0.0/24",  # us-east-1a — ALB node
  "10.10.1.0/24",  # us-east-1b — ALB node
]

private_subnet_cidrs = [
  "10.10.10.0/24", # us-east-1a — ECS tasks
  "10.10.11.0/24", # us-east-1b — ECS tasks
]

# 1 NAT GW for dev to save ~$32/month per NAT GW.
# Set to 2 for prod (one per AZ) for AZ-failure resilience.
nat_gateway_count = 1

# ---------------------------------------------------------------------------
# TLS
# ---------------------------------------------------------------------------
# Replace with your certificate ARN. To create one:
#   aws acm request-certificate \
#     --domain-name api.dev.yourdomain.com \
#     --validation-method DNS
acm_certificate_arn = "arn:aws:acm:us-east-1:ACCOUNT_ID:certificate/CERTIFICATE_ID"

# ---------------------------------------------------------------------------
# Application
# ---------------------------------------------------------------------------
app_port  = 8080
image_tag = "v1.0.0"

# ---------------------------------------------------------------------------
# ECS sizing (dev: smallest Fargate SKU)
# ---------------------------------------------------------------------------
task_cpu    = 256   # 0.25 vCPU
task_memory = 512   # 0.5 GB

desired_count = 1
min_capacity  = 1
max_capacity  = 2

# ---------------------------------------------------------------------------
# Observability
# ---------------------------------------------------------------------------
log_retention_days        = 30
enable_container_insights = false # Enable for prod (adds ~$0.35/task/month).

# ---------------------------------------------------------------------------
# Safety guards
# ---------------------------------------------------------------------------
enable_deletion_protection = false # Set to true in prod.
