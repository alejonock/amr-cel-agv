# =============================================================================
# modules/iam/main.tf
#
# Creates two IAM roles following the principle of least privilege:
#
#   1. ECS Task Execution Role  — used by the ECS agent (not the application)
#      to pull images from ECR and write logs to CloudWatch. This role never
#      runs inside the container.
#
#   2. ECS Task Role  — attached to the running container.  The application
#      code assumes this role for any AWS SDK calls (SSM Parameter Store,
#      Secrets Manager, S3, etc.). Starts empty; extend as needed.
#
# Separation of concerns:
#   Keeping these two roles distinct means a container compromise cannot abuse
#   the ECR pull or CloudWatch write permissions granted to the execution role.
# =============================================================================

data "aws_iam_policy_document" "ecs_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# ---------------------------------------------------------------------------
# 1. Task Execution Role
# ---------------------------------------------------------------------------
resource "aws_iam_role" "task_execution" {
  name               = "${var.project}-${var.environment}-ecs-task-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume_role.json

  tags = {
    Name = "${var.project}-${var.environment}-ecs-task-exec"
  }
}

# AWS-managed policy covering ECR image pull + CloudWatch log creation.
resource "aws_iam_role_policy_attachment" "task_execution_managed" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Inline policy to allow pulling secrets from Secrets Manager for injection
# into environment variables.  Secrets are referenced by ARN in the task
# definition; the execution role must be allowed to read them.
data "aws_iam_policy_document" "task_execution_secrets" {
  statement {
    sid    = "ReadSecrets"
    effect = "Allow"

    actions = [
      "secretsmanager:GetSecretValue",
      "ssm:GetParameters",         # Support both SSM Parameter Store and Secrets Manager.
      "kms:Decrypt",               # Required if secrets are encrypted with a customer-managed key.
    ]

    # Scope to resources in the same project/environment.  In production, narrow
    # this to explicit ARNs of the secrets this task actually uses.
    resources = [
      "arn:aws:secretsmanager:${var.aws_region}:*:secret:${var.project}/${var.environment}/*",
      "arn:aws:ssm:${var.aws_region}:*:parameter/${var.project}/${var.environment}/*",
    ]
  }
}

resource "aws_iam_role_policy" "task_execution_secrets" {
  name   = "secrets-access"
  role   = aws_iam_role.task_execution.id
  policy = data.aws_iam_policy_document.task_execution_secrets.json
}

# ---------------------------------------------------------------------------
# 2. Task Role (application identity)
# ---------------------------------------------------------------------------
resource "aws_iam_role" "task" {
  name               = "${var.project}-${var.environment}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume_role.json

  tags = {
    Name = "${var.project}-${var.environment}-ecs-task"
  }
}

# Start with a deny-all approach and add permissions only when the application
# actually needs them.  For this hello-world service the task role has no
# additional permissions, but the role exists so future capabilities (e.g.,
# S3 reads, DynamoDB writes) can be added without changing the task definition.
data "aws_iam_policy_document" "task_app_permissions" {
  # Example: allow the application to write custom metrics to CloudWatch.
  statement {
    sid    = "CustomMetrics"
    effect = "Allow"

    actions = [
      "cloudwatch:PutMetricData",
    ]

    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["${var.project}/${var.environment}"]
    }
  }
}

resource "aws_iam_role_policy" "task_app_permissions" {
  name   = "app-permissions"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.task_app_permissions.json
}
