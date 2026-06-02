# =============================================================================
# bootstrap/main.tf
#
# PURPOSE: Creates the S3 bucket and DynamoDB table used as Terraform remote
#          state backend.  This is a one-time, manual step that must be run
#          BEFORE executing `terraform init` in any environment folder.
#
# USAGE:
#   cd terraform/bootstrap
#   terraform init          # local state only — bootstrap manages itself
#   terraform apply -var="aws_region=us-east-1" -var="project=hello-platform"
#
# NOTE: This file intentionally uses local state (no backend block). That is
# the standard "chicken-and-egg" solution: the bootstrap creates the bucket
# that all other workspaces depend on.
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
      ManagedBy   = "terraform"
      Project     = var.project
      Environment = "bootstrap"
    }
  }
}

# ---------------------------------------------------------------------------
# Variables
# ---------------------------------------------------------------------------
variable "aws_region" {
  description = "AWS region where the state bucket will reside."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name used to build resource names."
  type        = string
  default     = "hello-platform"
}

# ---------------------------------------------------------------------------
# S3 bucket for Terraform state
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "tf_state" {
  # Bucket names are globally unique; append account ID to avoid collisions.
  bucket = "${var.project}-tf-state-${data.aws_caller_identity.current.account_id}"

  # Safety guard: prevent accidental deletion of the state bucket via
  # `terraform destroy`. Remove only if you are explicitly decommissioning.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  rule {
    apply_server_side_encryption_by_default {
      # AES-256 (SSE-S3) is sufficient for Terraform state; switch to
      # SSE-KMS for stricter key management requirements.
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# Block all public access at the bucket level — state files must never be
# publicly readable (they contain resource IDs, ARNs, and potential secrets).
resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# DynamoDB table for state locking
# ---------------------------------------------------------------------------
resource "aws_dynamodb_table" "tf_lock" {
  name         = "${var.project}-tf-lock"
  billing_mode = "PAY_PER_REQUEST" # No need to pre-provision capacity for occasional lock traffic.
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }
}

# ---------------------------------------------------------------------------
# Data sources
# ---------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Outputs (copy these into your backend configuration)
# ---------------------------------------------------------------------------
output "state_bucket" {
  description = "S3 bucket name for remote state."
  value       = aws_s3_bucket.tf_state.bucket
}

output "lock_table" {
  description = "DynamoDB table name for state locking."
  value       = aws_dynamodb_table.tf_lock.name
}
