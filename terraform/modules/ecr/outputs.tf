output "repository_url" {
  description = "Full URI for the ECR repository (used in Docker push commands and task definitions)."
  value       = aws_ecr_repository.this.repository_url
}

output "repository_arn" {
  description = "ARN of the ECR repository."
  value       = aws_ecr_repository.this.arn
}

output "registry_id" {
  description = "Registry ID (AWS account ID)."
  value       = aws_ecr_repository.this.registry_id
}
