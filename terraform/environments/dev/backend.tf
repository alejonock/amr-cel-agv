# =============================================================================
# environments/dev/backend.tf
#
# Remote state configuration for the dev environment.
# The S3 bucket and DynamoDB table are created by terraform/bootstrap/ BEFORE
# running `terraform init` here.
#
# To initialize: terraform init -backend-config=backend.hcl
# Or use the values inline below (substitute your account ID / region).
# =============================================================================

terraform {
  backend "s3" {
    bucket         = "hello-platform-tf-state-<YOUR_ACCOUNT_ID>"
    key            = "hello-platform/dev/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "hello-platform-tf-lock"
  }
}
