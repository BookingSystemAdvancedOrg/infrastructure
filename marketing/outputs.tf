output "function_names" {
  description = "Function name per marketing function"
  value       = { for k, f in aws_lambda_function.fn : k => f.function_name }
}

output "alias_names" {
  description = "Live alias name per function"
  value       = { for k, a in aws_lambda_alias.live : k => a.name }
}

output "alias_invoke_arns" {
  description = "Live alias invoke ARN per function (API Gateway integrations)"
  value       = { for k, a in aws_lambda_alias.live : k => a.invoke_arn }
}

output "role_names" {
  description = "Execution role name per function"
  value       = { for k, r in aws_iam_role.fn : k => r.name }
}

output "table_name" {
  description = "Marketing table name"
  value       = aws_dynamodb_table.marketing.name
}

output "table_arn" {
  description = "Marketing table ARN"
  value       = aws_dynamodb_table.marketing.arn
}

output "configuration_set_name" {
  description = "Marketing SES configuration set name (bounce and complaint events)"
  value       = aws_sesv2_configuration_set.marketing.configuration_set_name
}

output "configuration_set_arn" {
  description = "Marketing SES configuration set ARN"
  value       = aws_sesv2_configuration_set.marketing.arn
}

output "function_timeouts" {
  description = "Timeout in seconds per marketing function - the scheduled-job alarm window is derived from it"
  value       = { for k, f in aws_lambda_function.fn : k => f.timeout }
}
