output "secret_arn" {
  description = "ARN of the code pepper secret"
  value       = aws_secretsmanager_secret.code_pepper.arn
}
