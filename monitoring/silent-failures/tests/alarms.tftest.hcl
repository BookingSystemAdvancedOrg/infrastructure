# Mocked AWS, nothing created:
#   terraform -chdir=monitoring/silent-failures init -backend=false && terraform -chdir=monitoring/silent-failures test

mock_provider "aws" {}

variables {
  environment                        = "dev"
  alert_topic_arn                    = "arn:aws:sns:eu-north-1:123456789012:dev-platform-alerts"
  pre_token_generation_function_name = "dev-pre-token-generation"
  account_email_function_names = {
    tenant   = "dev-tenant-custom-message"
    operator = "dev-operator-custom-message"
  }
  demo_request_enabled         = true
  demo_request_function_name   = "dev-demo-request"
  marketing_send_function_name = "dev-marketing-send"
  marketing_sync_function_name = "dev-marketing-sync"
  order_payment_function_names = {
    webhook = "dev-webhook-payment-intent"
    status  = "dev-get-order"
  }
  checkout_function_name = "dev-payment-intent"
}

run "logins_and_account_emails" {
  command = plan

  assert {
    condition = (
      one([for q in aws_cloudwatch_metric_alarm.pre_token_generation_error_rate.metric_query : q.expression if q.id == "rate"]) == "IF(errors >= 3 AND invocations > 0, 100 * errors / invocations, 0)"
      && aws_cloudwatch_metric_alarm.pre_token_generation_error_rate.threshold == 50
    )
    error_message = "One refused account (a deliberate error) must not alarm; most logins failing must"
  }

  assert {
    condition = toset([for a in aws_cloudwatch_metric_alarm.account_email_errors : "${a.dimensions["FunctionName"]} ${a.metric_name} ${a.threshold}"]) == toset([
      "dev-tenant-custom-message Errors 1",
      "dev-operator-custom-message Errors 1",
    ])
    error_message = "One failed account email must alarm, in both pools"
  }

  assert {
    condition = toset([for a in aws_cloudwatch_metric_alarm.cognito_trigger_throttles : "${a.dimensions["FunctionName"]} ${a.metric_name} ${a.threshold}"]) == toset([
      "dev-tenant-custom-message Throttles 1",
      "dev-operator-custom-message Throttles 1",
      "dev-pre-token-generation Throttles 1",
    ])
    error_message = "Every Cognito trigger needs a throttle alarm"
  }
}

run "demo_requests" {
  command = plan

  assert {
    condition     = [for a in aws_cloudwatch_metric_alarm.demo_request_5xx : "${a.dimensions["FunctionName"]} ${a.metric_name} ${a.threshold}"] == ["dev-demo-request Url5xxCount 1"]
    error_message = "One demo request answered with 5xx must alarm"
  }
}

run "no_demo_request_function_no_alarm" {
  command = plan

  variables {
    demo_request_enabled       = false
    demo_request_function_name = ""
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.demo_request_5xx) == 0
    error_message = "Without a platform domain there is no function to watch"
  }
}

run "stuck_campaigns" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.marketing_send_run_failed.pattern == "MARKETING_SEND_RUN_FAILED"
      && aws_cloudwatch_log_metric_filter.marketing_send_run_failed.log_group_name == "/aws/lambda/dev-marketing-send"
      && aws_cloudwatch_log_metric_filter.marketing_send_run_failed.metric_transformation[0].name == aws_cloudwatch_metric_alarm.marketing_send_run_failed.metric_name
      && aws_cloudwatch_log_metric_filter.marketing_send_run_failed.metric_transformation[0].namespace == aws_cloudwatch_metric_alarm.marketing_send_run_failed.namespace
      && aws_cloudwatch_metric_alarm.marketing_send_run_failed.threshold == 3
      && aws_cloudwatch_metric_alarm.marketing_send_run_failed.period == 600
    )
    error_message = "A campaign that fails 3 times in 10 minutes must alarm"
  }
}

run "discount_code_used_twice" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.marketing_code_used_twice.log_group_name == "/aws/lambda/dev-marketing-sync"
      && aws_cloudwatch_log_metric_filter.marketing_code_used_twice.pattern == "code_used_twice"
      && aws_cloudwatch_log_metric_filter.marketing_code_used_twice.metric_transformation[0].name == aws_cloudwatch_metric_alarm.marketing_code_used_twice.metric_name
      && aws_cloudwatch_log_metric_filter.marketing_code_used_twice.metric_transformation[0].namespace == aws_cloudwatch_metric_alarm.marketing_code_used_twice.namespace
      && aws_cloudwatch_metric_alarm.marketing_code_used_twice.threshold == 1
    )
    error_message = "One discount code used by two paid orders must alarm"
  }
}

run "orders_paid_too_late" {
  command = plan

  assert {
    condition = (
      toset([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : "${f.log_group_name} ${f.pattern}"]) == toset([
        "/aws/lambda/dev-webhook-payment-intent ?PAID_ORDER_MISSING ?PAID_ORDER_LATE",
        "/aws/lambda/dev-get-order ?PAID_ORDER_MISSING ?PAID_ORDER_LATE",
      ])
      && alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : f.metric_transformation[0].name == aws_cloudwatch_metric_alarm.paid_order_problem.metric_name])
      && aws_cloudwatch_metric_alarm.paid_order_problem.threshold == 1
    )
    error_message = "One guest paying for a lost or past order must alarm"
  }
}

run "gift_card_debit_not_given_back" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.gift_card_reverse_failed.log_group_name == "/aws/lambda/dev-payment-intent"
      && aws_cloudwatch_log_metric_filter.gift_card_reverse_failed.pattern == "reverse_failed"
      && aws_cloudwatch_log_metric_filter.gift_card_reverse_failed.metric_transformation[0].name == aws_cloudwatch_metric_alarm.gift_card_reverse_failed.metric_name
      && aws_cloudwatch_metric_alarm.gift_card_reverse_failed.threshold == 1
    )
    error_message = "One gift card debit that could not be given back must alarm"
  }
}
