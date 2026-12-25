# The printer limit alarm. Mocked AWS, nothing created:
#   terraform -chdir=printing init -backend=false && terraform -chdir=printing test

mock_provider "aws" {}

variables {
  environment              = "dev"
  region                   = "eu-north-1"
  ecr_repository_urls      = { print-jobs = "jobs", print-device = "device" }
  tenant_table_name        = "tenant-table-name"
  location_table_name      = "location-table-name"
  location_id_index_name   = "location-id-index-name"
  user_table_name          = "user-table-name"
  order_table_name         = "order-table-name"
  order_table_arn          = "arn:aws:dynamodb:eu-north-1:123456789012:table/x"
  order_stream_arn         = "arn:aws:dynamodb:eu-north-1:123456789012:table/x/stream/2026-01-01T00:00:00.000"
  print_table_name         = "print-table-name"
  print_table_arn          = "arn:aws:dynamodb:eu-north-1:123456789012:table/x"
  print_stream_dlq_arn     = "arn:aws:sqs:eu-north-1:123456789012:dev-print-stream-dlq"
  request_guard_table_name = "request-guard-table-name"
  request_guard_table_arn  = "arn:aws:dynamodb:eu-north-1:123456789012:table/x"
  print_server_url         = "print-server-url"
  alert_topic_arn          = "arn:aws:sns:eu-north-1:123456789012:dev-platform-alerts"
  print_device_rate_limit  = 100
}

run "the_printer_alarm_follows_the_limit" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.device_requests.threshold == 4200
      && aws_cloudwatch_metric_alarm.device_requests.dimensions.FunctionName == "dev-print-device"
      && aws_cloudwatch_metric_alarm.device_requests.period == 60
      && aws_cloudwatch_metric_alarm.device_requests.evaluation_periods == 5
    )
    error_message = "The alarm must fire at 70% of the printer limit for 5 minutes"
  }
}
