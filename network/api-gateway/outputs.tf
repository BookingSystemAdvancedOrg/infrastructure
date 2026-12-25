output "api_id" {
  description = "ID of the HTTP API"
  value       = aws_apigatewayv2_api.this.id
}

output "api_endpoint" {
  description = "Default invoke URL of the HTTP API - base URL the front-end calls (e.g. https://xxxx.execute-api.eu-north-1.amazonaws.com)"
  value       = aws_apigatewayv2_stage.this.invoke_url
}

output "api_name" {
  description = "Name of the HTTP API (for alarm texts)"
  value       = aws_apigatewayv2_api.this.name
}

output "access_log_group_name" {
  description = "Log group of the API's access log (one JSON line per request, no path, query or address)"
  value       = aws_cloudwatch_log_group.access.name
}

output "critical_route_keys" {
  description = "Route keys of booking and ordering whose 5xx alarm (monitoring/alerts)"
  value       = local.critical_route_keys
}

output "detailed_metric_route_keys" {
  description = "Route keys with their own CloudWatch metrics (Method, Resource, Stage) - their 4xx is alarmed (monitoring/alerts)"
  value       = [for r in aws_apigatewayv2_stage.this.route_settings : r.route_key if r.detailed_metrics_enabled == true]
}
