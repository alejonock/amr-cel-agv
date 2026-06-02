# =============================================================================
# modules/observability/main.tf
#
# For a dev environment, the challenge specifies:
#   "a single log group, one metric or alarm, and a working /health endpoint
#    fully satisfies this requirement."
#
# We implement a minimal but extensible setup:
#   • 1 CPU utilization alarm (paging threshold in prod)
#   • 1 task count alarm (alert if the service has 0 healthy tasks)
#   • 1 CloudWatch Dashboard (all key metrics in one view)
# =============================================================================

# ---------------------------------------------------------------------------
# Alarm: High CPU Utilization
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "${var.project}-${var.environment}-cpu-high"
  alarm_description   = "ECS service CPU utilization above ${var.cpu_alarm_threshold}% for 5 minutes"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/ECS"
  period              = 150 # 2.5 minutes per period × 2 = 5 minutes sustained.
  statistic           = "Average"
  threshold           = var.cpu_alarm_threshold
  treat_missing_data  = "notBreaching"

  dimensions = {
    ClusterName = var.ecs_cluster_name
    ServiceName = var.ecs_service_name
  }

  alarm_actions = var.alarm_sns_topic_arn != "" ? [var.alarm_sns_topic_arn] : []
  ok_actions    = var.alarm_sns_topic_arn != "" ? [var.alarm_sns_topic_arn] : []

  tags = { Name = "${var.project}-${var.environment}-cpu-high" }
}

# ---------------------------------------------------------------------------
# Alarm: Service Running Task Count = 0
# This is the most critical alarm — it fires when ALL tasks are unhealthy.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "no_running_tasks" {
  alarm_name          = "${var.project}-${var.environment}-no-running-tasks"
  alarm_description   = "ECS service has 0 running tasks — service is down"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "RunningTaskCount"
  namespace           = "ECS/ContainerInsights"
  period              = 60
  statistic           = "Average"
  threshold           = 1
  treat_missing_data  = "breaching" # Missing data = tasks not reporting = potential outage.

  dimensions = {
    ClusterName = var.ecs_cluster_name
    ServiceName = var.ecs_service_name
  }

  alarm_actions = var.alarm_sns_topic_arn != "" ? [var.alarm_sns_topic_arn] : []

  tags = { Name = "${var.project}-${var.environment}-no-running-tasks" }
}

# ---------------------------------------------------------------------------
# CloudWatch Dashboard
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${var.project}-${var.environment}"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0; y = 0; width = 12; height = 6
        properties = {
          title   = "ECS CPU & Memory Utilization"
          view    = "timeSeries"
          stacked = false
          metrics = [
            ["AWS/ECS", "CPUUtilization",    "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "CPU %", color = "#d62728" }],
            ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "Memory %", color = "#1f77b4" }],
          ]
          period = 60
          yAxis  = { left = { min = 0, max = 100 } }
        }
      },
      {
        type   = "metric"
        x      = 12; y = 0; width = 12; height = 6
        properties = {
          title   = "ALB Request Count & 5xx Errors"
          view    = "timeSeries"
          metrics = [
            ["AWS/ApplicationELB", "RequestCount",      "LoadBalancer", var.alb_arn_suffix, { label = "Requests", stat = "Sum" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { label = "5xx Errors", stat = "Sum", color = "#d62728" }],
          ]
          period = 60
        }
      },
      {
        type   = "metric"
        x      = 0; y = 6; width = 12; height = 6
        properties = {
          title   = "ALB Target Response Time (p99)"
          view    = "timeSeries"
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p99", label = "p99 Latency (s)" }],
          ]
          period = 60
        }
      },
      {
        type   = "alarm"
        x      = 12; y = 6; width = 12; height = 6
        properties = {
          title  = "Active Alarms"
          alarms = [
            aws_cloudwatch_metric_alarm.cpu_high.arn,
            aws_cloudwatch_metric_alarm.no_running_tasks.arn,
          ]
        }
      },
    ]
  })
}
