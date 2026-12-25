# Rollback alarms. Mocked AWS, nothing created:
#   terraform -chdir=orchestration/lambda-releases init -backend=false && terraform -chdir=orchestration/lambda-releases test

mock_provider "aws" {}

override_resource {
  target          = aws_codedeploy_deployment_config.lambda
  override_during = plan
  values = {
    id = "lambda-canary"
  }
}

override_resource {
  target          = aws_iam_role.codedeploy
  override_during = plan
  values = {
    arn = "arn:aws:iam::123456789012:role/lambda-releases-codedeploy-role"
  }
}

variables {
  environment             = "prod"
  traffic_shift_type      = "TimeBasedCanary"
  rollback_alarms_enabled = true
  alert_topic_arn         = "arn:aws:sns:eu-north-1:123456789012:platform-alerts"

  throttle_excluded_function = "site-translate"
  functions = {
    get-menu       = { alias_name = "live" }
    payment-intent = { alias_name = "live", error_rate_alarm = true }
  }
}

run "every_group_watches_its_errors_and_the_shared_throttles" {
  command = plan

  assert {
    condition = alltrue([
      for k, g in aws_codedeploy_deployment_group.this :
      toset(g.alarm_configuration[0].alarms) == toset(["${k}-live-error-rate", "lambda-throttles"])
    ]) && length(aws_codedeploy_deployment_group.this) == 2
    error_message = "Every deployment group must list its own error alarm and the shared throttle alarm"
  }

  assert {
    condition = (
      one([for q in aws_cloudwatch_metric_alarm.lambda_throttles[0].metric_query : q.expression if q.return_data == true]) == "SUM([total, -excluded])"
      && aws_cloudwatch_metric_alarm.lambda_throttles[0].threshold == 5
    )
    error_message = "One account-wide throttle alarm: 5 in a minute, without the excluded function"
  }

  assert {
    condition = {
      for q in aws_cloudwatch_metric_alarm.lambda_throttles[0].metric_query :
      q.id => "${q.metric[0].metric_name} ${q.metric[0].stat} ${q.metric[0].period} ${try(q.metric[0].dimensions.FunctionName, "all")}" if q.return_data != true
    } == { total = "Throttles Sum 60 all", excluded = "Throttles Sum 60 site-translate" }
    error_message = "The translator's own throttles are subtracted from the account's"
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.error_rate["get-menu"].metric_name == "Errors"
      && aws_cloudwatch_metric_alarm.error_rate["get-menu"].threshold == 3
      && aws_cloudwatch_metric_alarm.error_rate["get-menu"].comparison_operator == "GreaterThanOrEqualToThreshold"
      && aws_cloudwatch_metric_alarm.error_rate["get-menu"].dimensions["Resource"] == "get-menu:live"
      && length(aws_cloudwatch_metric_alarm.error_rate["get-menu"].metric_query) == 0
    )
    error_message = "By default the error alarm is a plain count on the live alias"
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.error_rate["payment-intent"].metric_query) == 3
    error_message = "error_rate_alarm keeps the rate version"
  }
}

run "no_alarms_outside_prod" {
  command = plan

  variables {
    environment             = "dev"
    rollback_alarms_enabled = false
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.error_rate) == 0 && length(aws_cloudwatch_metric_alarm.lambda_throttles) == 0
    error_message = "Dev has no rollback alarms"
  }
}
