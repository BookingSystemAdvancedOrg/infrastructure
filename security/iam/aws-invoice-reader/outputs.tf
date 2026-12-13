output "role_arn" {
  description = "ARN of the AWS invoice reader role"
  value       = aws_iam_role.this.arn
}
