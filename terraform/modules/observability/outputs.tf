output "cpu_alarm_arn" { value = aws_cloudwatch_metric_alarm.cpu_high.arn }
output "no_tasks_alarm_arn" { value = aws_cloudwatch_metric_alarm.no_running_tasks.arn }
output "dashboard_name" { value = aws_cloudwatch_dashboard.main.dashboard_name }
