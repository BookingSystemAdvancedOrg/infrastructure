# Merged by the root config.tf (local.feature_wiring) into lambda releases,
# the tenant-context policy and the API Gateway integrations.
output "wiring" {
  value = {
    lambda_releases         = { (aws_lambda_function.fn.function_name) = { alias_name = aws_lambda_alias.live.name } }
    tenant_aware_role_names = { events_tickets = aws_iam_role.fn.name }
    staff_check_role_names  = { events_tickets = aws_iam_role.fn.name }
    api_integrations = {
      "events-tickets" = {
        function_name = aws_lambda_function.fn.function_name
        invoke_arn    = aws_lambda_alias.live.invoke_arn
      }
    }
  }
}

# Dev twins: Booqy Console's seeder invokes this live alias as the twin's owner (dev only).
output "api_alias_arn" {
  value = aws_lambda_alias.live.arn
}

output "function_name" {
  description = "Name of the events-tickets function (monitoring/silent-failures reads its log)"
  value       = aws_lambda_function.fn.function_name
}
