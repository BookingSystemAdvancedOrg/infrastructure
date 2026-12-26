# The translator's own throttle alarm. Mocked AWS, nothing created:
#   terraform -chdir=site-translate init -backend=false && terraform -chdir=site-translate test

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

variables {
  environment              = "prod"
  region                   = "eu-north-1"
  ecr_repository_url       = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/site-translate"
  tenant_table_name        = "tenants"
  tenant_table_arn         = "arn:aws:dynamodb:eu-north-1:123456789012:table/tenants"
  request_guard_table_name = "request-guard"
  request_guard_table_arn  = "arn:aws:dynamodb:eu-north-1:123456789012:table/request-guard"
  alert_topic_arn          = "arn:aws:sns:eu-north-1:123456789012:platform-alerts"
  site_waf_secret          = "test"
  cloudfront_edge_secret   = "test"
  ip_requests_per_5min     = 100
  ip_chars_per_hour        = 1000
  tenant_chars_per_30d     = 10000
  global_chars_per_30d     = 100000
}

run "lasting_translator_throttling_alarms" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.throttles.metric_name == "Throttles"
      && aws_cloudwatch_metric_alarm.throttles.dimensions == tomap({ FunctionName = "site-translate" })
      && aws_cloudwatch_metric_alarm.throttles.threshold == 20
      && aws_cloudwatch_metric_alarm.throttles.period == 300
      && aws_cloudwatch_metric_alarm.throttles.datapoints_to_alarm == 2
      && aws_cloudwatch_metric_alarm.throttles.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.throttles.treat_missing_data == "notBreaching"
    )
    error_message = "20 throttles per 5 minutes in 2 of 3 periods must mail"
  }
}
