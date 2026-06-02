# =============================================================================
# modules/ecs/main.tf
#
# Creates:
#   • ECS Cluster (Fargate + Fargate Spot capacity providers)
#   • Task Definition with CloudWatch log driver
#   • ECS Service with rolling update deployment
#   • Security Group allowing only traffic from the ALB
# =============================================================================

# ---------------------------------------------------------------------------
# ECS Cluster
# ---------------------------------------------------------------------------
resource "aws_ecs_cluster" "this" {
  name = "${var.project}-${var.environment}"

  # Container Insights adds per-task CPU/memory metrics to CloudWatch.
  # The cost is ~$0.35/task/month — acceptable for prod, optional for dev.
  setting {
    name  = "containerInsights"
    value = var.enable_container_insights ? "enabled" : "disabled"
  }

  tags = {
    Name = "${var.project}-${var.environment}-cluster"
  }
}

# ---------------------------------------------------------------------------
# Capacity Providers
#
# Strategy: prefer FARGATE_SPOT (up to 70% cheaper) with a FARGATE base of 1
# to maintain availability during spot reclamations.  For prod, increase the
# FARGATE base or switch entirely to FARGATE if availability is critical.
# ---------------------------------------------------------------------------
resource "aws_ecs_cluster_capacity_providers" "this" {
  cluster_name = aws_ecs_cluster.this.name

  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = 1   # Always keep at least 1 task on FARGATE.
    weight            = 1
  }

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    base              = 0
    weight            = 4   # Prefer Spot for additional tasks.
  }
}

# ---------------------------------------------------------------------------
# CloudWatch Log Group (owned by the ECS module so lifecycle is coupled to
# the service; the observability module creates alarms against this group).
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.project}/${var.environment}"
  retention_in_days = var.log_retention_days

  tags = {
    Name = "${var.project}-${var.environment}-logs"
  }
}

# ---------------------------------------------------------------------------
# Task Definition
# ---------------------------------------------------------------------------
resource "aws_ecs_task_definition" "app" {
  family                   = "${var.project}-${var.environment}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"  # Required for Fargate.
  cpu                      = var.task_cpu
  memory                   = var.task_memory
  execution_role_arn       = var.task_execution_role_arn
  task_role_arn            = var.task_role_arn

  container_definitions = jsonencode([
    {
      name      = var.project
      image     = "${var.ecr_repository_url}:${var.image_tag}"
      essential = true

      portMappings = [
        {
          containerPort = var.app_port
          protocol      = "tcp"
        }
      ]

      # Environment variables: non-sensitive configuration injected at runtime.
      # Secrets (e.g., DB passwords) should use the 'secrets' block below which
      # fetches values from Secrets Manager and never stores them in plaintext
      # in the task definition.
      environment = [
        { name = "APP_NAME",    value = var.project },
        { name = "ENVIRONMENT", value = var.environment },
        { name = "APP_VERSION", value = var.image_tag },
        { name = "PORT",        value = tostring(var.app_port) },
      ]

      # Uncomment when you have secrets in AWS Secrets Manager:
      # secrets = [
      #   {
      #     name      = "DB_PASSWORD"
      #     valueFrom = "arn:aws:secretsmanager:${var.aws_region}:ACCOUNT:secret:${var.project}/${var.environment}/db-password"
      #   }
      # ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = "ecs"
        }
      }

      # Health check mirrors the ALB health check.  ECS uses this to determine
      # if a task is healthy before the ALB directs traffic to it.
      healthCheck = {
        command     = ["CMD-SHELL", "curl -sf http://localhost:${var.app_port}/health || exit 1"]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }

      # Linux security options — harden the container runtime.
      linuxParameters = {
        initProcessEnabled = true  # Enables init process to reap zombie processes.
      }

      readonlyRootFilesystem = false  # Set to true if the app doesn't need to write to disk.
    }
  ])

  tags = {
    Name = "${var.project}-${var.environment}-task"
  }
}

# ---------------------------------------------------------------------------
# Security Group — ECS Tasks
#
# Allow inbound only from the ALB security group on the application port.
# All other inbound traffic is denied.  Outbound is unrestricted (tasks need
# to pull packages, call AWS APIs, etc.) but can be tightened further.
# ---------------------------------------------------------------------------
resource "aws_security_group" "ecs_tasks" {
  name        = "${var.project}-${var.environment}-ecs-tasks-sg"
  description = "Allow traffic from ALB to ECS tasks only"
  vpc_id      = var.vpc_id

  ingress {
    description     = "App port from ALB only"
    from_port       = var.app_port
    to_port         = var.app_port
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  egress {
    description = "Allow all outbound (ECR pull, CloudWatch, Secrets Manager)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project}-${var.environment}-ecs-tasks-sg"
  }
}

# ---------------------------------------------------------------------------
# ECS Service
# ---------------------------------------------------------------------------
resource "aws_ecs_service" "app" {
  name            = "${var.project}-${var.environment}"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = var.desired_count

  # Deployment configuration: rolling update.
  # minimum_healthy_percent = 100 + maximum_percent = 200 means ECS launches new
  # tasks before stopping old ones — zero-downtime deployment.
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  deployment_circuit_breaker {
    enable   = true   # Automatically roll back if the new deployment fails health checks.
    rollback = true
  }

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false # Tasks run in private subnets; they reach the internet via NAT GW.
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = var.project
    container_port   = var.app_port
  }

  # Prevent Terraform from resetting the desired count when autoscaling is active.
  lifecycle {
    ignore_changes = [desired_count]
  }

  depends_on = [var.alb_https_listener_arn]

  tags = {
    Name = "${var.project}-${var.environment}-service"
  }
}

# ---------------------------------------------------------------------------
# Auto Scaling (Application Auto Scaling)
# ---------------------------------------------------------------------------
resource "aws_appautoscaling_target" "ecs" {
  max_capacity       = var.max_capacity
  min_capacity       = var.min_capacity
  resource_id        = "service/${aws_ecs_cluster.this.name}/${aws_ecs_service.app.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

# Scale out when average CPU > 70% for 2 consecutive minutes.
resource "aws_appautoscaling_policy" "cpu" {
  name               = "${var.project}-${var.environment}-cpu-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.ecs.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs.service_namespace

  target_tracking_scaling_policy_configuration {
    target_value       = 70.0
    scale_in_cooldown  = 300  # Wait 5 minutes before scaling in to avoid flapping.
    scale_out_cooldown = 60

    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}
