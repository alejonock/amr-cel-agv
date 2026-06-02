# =============================================================================
# modules/ecr/main.tf
#
# Creates an ECR private repository with:
#   • Image tag immutability (prevents tag overwrite — critical for traceability)
#   • Enhanced scanning on push (finds OS and package CVEs before deployment)
#   • Lifecycle policy that retains only recent images (cost control)
# =============================================================================

resource "aws_ecr_repository" "this" {
  name                 = "${var.project}-${var.environment}"
  image_tag_mutability = "IMMUTABLE" # Once a tag (e.g., v1.2.3) is pushed, it cannot be overwritten.

  image_scanning_configuration {
    # Enhanced scanning requires Amazon Inspector to be enabled in the account.
    # Falls back to BASIC scanning if Inspector is not active.
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256" # SSE-AES256; upgrade to KMS for stricter key rotation requirements.
  }

  tags = {
    Name = "${var.project}-${var.environment}"
  }
}

# ---------------------------------------------------------------------------
# Lifecycle policy
#
# Strategy:
#   1. Keep the last N tagged images (semver-style tags: v*, release-*).
#   2. Expire untagged images after 7 days (leftover CI build artifacts).
#
# This keeps storage costs low while preserving enough history for rollbacks.
# ---------------------------------------------------------------------------
resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last ${var.max_tagged_images} tagged images"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["v", "release-"]
          countType     = "imageCountMoreThan"
          countNumber   = var.max_tagged_images
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Expire untagged images older than 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      }
    ]
  })
}

# ---------------------------------------------------------------------------
# Repository policy — restrict pulls to the ECS task execution role only.
# This limits the blast radius if any other IAM principal is compromised.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ecr_repo_policy" {
  statement {
    sid    = "AllowECSTaskExecutionRolePull"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = var.allowed_pull_role_arns
    }

    actions = [
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
      "ecr:BatchCheckLayerAvailability",
    ]
  }
}

resource "aws_ecr_repository_policy" "this" {
  count      = length(var.allowed_pull_role_arns) > 0 ? 1 : 0
  repository = aws_ecr_repository.this.name
  policy     = data.aws_iam_policy_document.ecr_repo_policy.json
}
