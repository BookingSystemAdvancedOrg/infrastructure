output "function_name" {
  description = "Name of the insights-rollup Lambda"
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "ARN of the insights-rollup Lambda"
  value       = aws_lambda_function.this.arn
}

output "invoke_arn" {
  description = "Invoke ARN of the insights-rollup Lambda - for wiring into API Gateway or a Function URL later"
  value       = aws_lambda_function.this.invoke_arn
}

output "alias_name" {
  description = "Name of the alias every caller invokes"
  value       = aws_lambda_alias.live.name
}

output "alias_arn" {
  description = "Qualified ARN of the live alias - use this (not function_arn) as an invoke / event source / Scheduler target"
  value       = aws_lambda_alias.live.arn
}

output "alias_invoke_arn" {
  description = "Invoke ARN of the live alias - for API Gateway integrations"
  value       = aws_lambda_alias.live.invoke_arn
}

output "timeout" {
  description = "Function timeout in seconds - the scheduled-job alarm window is derived from it"
  value       = aws_lambda_function.this.timeout
}
