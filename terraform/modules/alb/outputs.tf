output "alb_arn" {
  value = aws_lb.this.arn
}

output "alb_dns_name" {
  description = "DNS name of the ALB. Create a Route 53 ALIAS record pointing to this."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Hosted zone ID of the ALB (for Route 53 ALIAS records)."
  value       = aws_lb.this.zone_id
}

output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}

output "alb_security_group_id" {
  description = "Security group ID of the ALB (used to scope ECS task ingress rules)."
  value       = aws_security_group.alb.id
}
