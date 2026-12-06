output "stripe_secret_arn" {
  description = "ARN of the platform Stripe API key secret - every Lambda that calls Stripe reads it at cold start"
  value       = aws_secretsmanager_secret.stripe.arn
}

output "cost_report_drive_secret_arn" {
  description = "ARN of the Google Drive OAuth secret of the AWS cost report (platform-tenants reads and writes it)"
  value       = aws_secretsmanager_secret.cost_report_drive.arn
}
