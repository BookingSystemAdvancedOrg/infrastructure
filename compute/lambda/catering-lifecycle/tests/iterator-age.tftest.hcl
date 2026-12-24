# Catering timers and invoices that lag behind the stream must be noticed.
# Mocked AWS, nothing created:
#   terraform -chdir=compute/lambda/catering-lifecycle init -backend=false && terraform -chdir=compute/lambda/catering-lifecycle test

mock_provider "aws" {
  mock_resource "aws_lambda_function" {
    defaults = { version = "1" }
  }
}

variables {
  environment                         = "dev"
  role_arn                            = "arn:aws:iam::123456789012:role/dev-catering-lifecycle-role"
  ecr_repository_url                  = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-catering-lifecycle"
  catering_requests_table_name        = "dev-catering-requests"
  catering_request_history_table_name = "dev-catering-request-history"
  location_table_name                 = "dev-location"
  stripe_secret_arn                   = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:a"
  stripe_api_version                  = "2026-01-01"
  schedule_group_name                 = "dev-schedule-group"
  scheduler_invoke_role_arn           = "arn:aws:iam::123456789012:role/dev-scheduler"
  scheduler_dlq_arn                   = "arn:aws:sqs:eu-north-1:123456789012:dev-scheduled-dlq"
  failure_destination_arn             = "arn:aws:sqs:eu-north-1:123456789012:dev-scheduled-dlq"
  tenant_table_name                   = "dev-tenant"
  location_id_index_name              = "byLocationId"
  signing_provider_secret_arn         = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:b"
  alert_topic_arn                     = "arn:aws:sns:eu-north-1:123456789012:dev-platform-alerts"
}

run "late_timers_alarm" {
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.iterator_age.namespace == "AWS/Lambda"
      && aws_cloudwatch_metric_alarm.iterator_age.metric_name == "IteratorAge"
      && aws_cloudwatch_metric_alarm.iterator_age.dimensions["FunctionName"] == "dev-catering-lifecycle"
      && aws_cloudwatch_metric_alarm.iterator_age.statistic == "Maximum"
      && aws_cloudwatch_metric_alarm.iterator_age.period == 60
      && aws_cloudwatch_metric_alarm.iterator_age.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.iterator_age.comparison_operator == "GreaterThanThreshold"
      && aws_cloudwatch_metric_alarm.iterator_age.treat_missing_data == "notBreaching"
    )
    error_message = "Three minutes in a row behind the stream must alarm, and an idle stream must not"
  }

  # IteratorAge is in milliseconds.
  assert {
    condition     = aws_cloudwatch_metric_alarm.iterator_age.threshold == 10 * 60 * 1000
    error_message = "Catering timers more than 10 minutes late must alarm"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.iterator_age.alarm_actions == toset([var.alert_topic_arn]) && aws_cloudwatch_metric_alarm.iterator_age.ok_actions == null
    error_message = "The alarm emails the operators, and not when it is over"
  }
}
