variable "project" {
  type = string
}

variable "environment" {
  type = string
}

variable "max_tagged_images" {
  description = "Number of tagged images to retain before the lifecycle policy expires older ones."
  type        = number
  default     = 10
}

variable "allowed_pull_role_arns" {
  description = "List of IAM role ARNs allowed to pull from this ECR repository."
  type        = list(string)
  default     = []
}
