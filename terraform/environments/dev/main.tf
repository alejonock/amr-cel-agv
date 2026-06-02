# =============================================================================
# environments/dev/main.tf
#
# Composes all platform modules for the dev environment.  The only file that
# should differ between dev, staging, and prod is the .tfvars file (and
# backend.tf for the state key).
# =============================================================================

terraform {
  required_version = ">= 1.7"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
      Owner       = "platform-engineering"
      CostCenter  = var.cost_center
    }
  }
}

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------
module "networking" {
  source = "../../modules/networking"

  project              = var.project
  environment          = var.environment
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  nat_gateway_count    = var.nat_gateway_count
}

# ---------------------------------------------------------------------------
# ECR
# ---------------------------------------------------------------------------
module "ecr" {
  source = "../../modules/ecr"

  project     = var.project
  environment = var.environment

  allowed_pull_role_arns = [module.iam.task_execution_role_arn]

  depends_on = [module.iam]
}

# ---------------------------------------------------------------------------
# IAM
# ---------------------------------------------------------------------------
module "iam" {
  source = "../../modules/iam"

  project     = var.project
  environment = var.environment
  aws_region  = var.aws_region
}

# ---------------------------------------------------------------------------
# ALB
# ---------------------------------------------------------------------------
module "alb" {
  source = "../../modules/alb"

  project                    = var.project
  environment                = var.environment
  vpc_id                     = module.networking.vpc_id
  public_subnet_ids          = module.networking.public_subnet_ids
  app_port                   = var.app_port
  acm_certificate_arn        = var.acm_certificate_arn
  enable_deletion_protection = var.enable_deletion_protection

  depends_on = [module.networking]
}

# ---------------------------------------------------------------------------
# ECS
# ---------------------------------------------------------------------------
module "ecs" {
  source = "../../modules/ecs"

  project                   = var.project
  environment               = var.environment
  aws_region                = var.aws_region
  vpc_id                    = module.networking.vpc_id
  private_subnet_ids        = module.networking.private_subnet_ids
  alb_security_group_id     = module.alb.alb_security_group_id
  target_group_arn          = module.alb.target_group_arn
  alb_https_listener_arn    = module.alb.alb_arn  # Used for depends_on ordering.
  task_execution_role_arn   = module.iam.task_execution_role_arn
  task_role_arn             = module.iam.task_role_arn
  ecr_repository_url        = module.ecr.repository_url
  image_tag                 = var.image_tag
  app_port                  = var.app_port
  task_cpu                  = var.task_cpu
  task_memory               = var.task_memory
  desired_count             = var.desired_count
  min_capacity              = var.min_capacity
  max_capacity              = var.max_capacity
  log_retention_days        = var.log_retention_days
  enable_container_insights = var.enable_container_insights

  depends_on = [module.networking, module.alb, module.iam, module.ecr]
}

# ---------------------------------------------------------------------------
# Observability
# ---------------------------------------------------------------------------
module "observability" {
  source = "../../modules/observability"

  project          = var.project
  environment      = var.environment
  ecs_cluster_name = module.ecs.cluster_name
  ecs_service_name = module.ecs.service_name
  alb_arn_suffix   = module.alb.alb_arn

  depends_on = [module.ecs, module.alb]
}
