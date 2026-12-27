output "state_bucket" {
  value = aws_s3_bucket.main["state"].id
}

output "backup_bucket" {
  value = aws_s3_bucket.main["backups"].id
}

output "github_actions_role_arn" {
  value = aws_iam_role.github_actions.arn
}
