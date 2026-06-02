variable "project" { type = string }
variable "environment" { type = string }
variable "ecs_cluster_name" { type = string }
variable "ecs_service_name" { type = string }
variable "alb_arn_suffix" { type = string }
variable "cpu_alarm_threshold" { type = number; default = 80 }
variable "alarm_sns_topic_arn" { type = string; default = "" }
