output "rds_host" {
  value = aws_db_instance.postgres.address
}

output "rds_secret_arn" {
  description = "Secrets Manager secret that holds the RDS master password"
  value       = aws_db_instance.postgres.master_user_secret[0].secret_arn
}

output "cloudfront_load_balancer_security_group_id" {
  description = "Security group ID for the Kubernetes load balancer"
  value       = aws_security_group.cloudfront_load_balancer.id
}
