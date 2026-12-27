variable "cluster_admin_arn" {
  description = "IAM identity that runs start and stop. Keep it equal to CLUSTER_ADMIN_ARN in scripts/config.sh"
  type        = string
  default     = "arn:aws:iam::533267148415:user/maor-admin"
}
