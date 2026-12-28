variable "github_repository_id" {
  description = "Numeric ID of maornaim/gym-aws. Read it with: gh api repos/maornaim/gym-aws --jq .id"
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "The repository ID must contain only digits."
  }
}

variable "budget_alert_email" {
  description = "Email address for the budget alerts. Keep it in terraform.tfvars, which is not in Git"
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+$", var.budget_alert_email))
    error_message = "The value must be an email address."
  }
}
