# =============================================================================
# modules/alb/main.tf
#
# Creates an internet-facing Application Load Balancer that:
#   • Redirects HTTP (port 80) → HTTPS (port 443)
#   • Terminates TLS using an ACM certificate
#   • Forwards HTTPS traffic to the ECS target group
#   • Includes security group rules that allow only 80/443 from the internet
# =============================================================================

# ---------------------------------------------------------------------------
# Security Group — ALB
# ---------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.project}-${var.environment}-alb-sg"
  description = "Allow HTTP and HTTPS from internet to ALB"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP — redirected to HTTPS"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS — TLS terminated at ALB"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow all outbound (to ECS tasks in private subnets)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project}-${var.environment}-alb-sg"
  }
}

# ---------------------------------------------------------------------------
# Application Load Balancer
# ---------------------------------------------------------------------------
resource "aws_lb" "this" {
  name               = "${var.project}-${var.environment}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.public_subnet_ids

  # Enable access logs for auditing and troubleshooting.
  # Requires an S3 bucket with an appropriate bucket policy.
  # access_logs {
  #   bucket  = var.access_log_bucket
  #   prefix  = "${var.project}/${var.environment}"
  #   enabled = true
  # }

  # ALBs should not be deleted accidentally in production.
  enable_deletion_protection = var.enable_deletion_protection

  tags = {
    Name = "${var.project}-${var.environment}-alb"
  }
}

# ---------------------------------------------------------------------------
# Target Group
# ---------------------------------------------------------------------------
resource "aws_lb_target_group" "app" {
  name        = "${var.project}-${var.environment}-tg"
  port        = var.app_port
  protocol    = "HTTP" # TLS is terminated at the ALB; traffic to ECS is plain HTTP within the VPC.
  target_type = "ip"   # Required for Fargate (tasks do not have a stable instance ID).
  vpc_id      = var.vpc_id

  health_check {
    enabled             = true
    path                = "/health"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  # Drain connections gracefully before a task is stopped (e.g., during a
  # rolling deployment or scale-in event).
  deregistration_delay = 30

  tags = {
    Name = "${var.project}-${var.environment}-tg"
  }
}

# ---------------------------------------------------------------------------
# Listeners
# ---------------------------------------------------------------------------

# HTTP listener: redirect all traffic to HTTPS.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

# HTTPS listener: forward to the ECS target group.
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06" # TLS 1.2+ only; supports TLS 1.3.
  certificate_arn   = var.acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
