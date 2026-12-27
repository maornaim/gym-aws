variable "github_repository_id" {
  description = "Numeric ID of maornaim/gym-aws. Read it with: gh api repos/maornaim/gym-aws --jq .id"
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "The repository ID must contain only digits."
  }
}

variable "create_github_oidc_provider" {
  description = "An AWS account holds one GitHub OIDC provider. Keep false while aws-project manages it."
  type        = bool
  default     = false
}
