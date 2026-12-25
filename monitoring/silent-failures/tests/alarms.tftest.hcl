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
    tickets = "dev-events-tickets"
    gifts   = "dev-gift-cards"
  }
  checkout_function_name   = "dev-payment-intent"
  gift_cards_function_name = "dev-gift-cards"
  stripe_function_names = {
    payment-intent = "dev-payment-intent"
    mark-arrived   = "dev-mark-arrived"
  }
  notification_function_name = "dev-notification"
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

run "paid_without_an_order" {
  command = plan

  assert {
    condition = toset([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : f.log_group_name]) == toset([
      "/aws/lambda/dev-webhook-payment-intent",
      "/aws/lambda/dev-get-order",
      "/aws/lambda/dev-events-tickets",
      "/aws/lambda/dev-gift-cards",
    ])
    error_message = "Orders, event tickets and gift cards must all be watched"
  }

  assert {
    condition     = alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : contains(split(" ", f.pattern), "?PAID_ORDER_MISSING")])
    error_message = "A paid order that is gone must alarm"
  }

  assert {
    condition     = alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : contains(split(" ", f.pattern), "?PAID_ORDER_LATE")])
    error_message = "An order paid after its day must alarm"
  }

  assert {
    condition     = alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : contains(split(" ", f.pattern), "?PAID_TICKET_MISSING")])
    error_message = "A paid ticket order that is gone must alarm"
  }

  assert {
    condition     = alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : contains(split(" ", f.pattern), "?PAID_GIFT_CARD_MISSING")])
    error_message = "A paid gift card that is gone must alarm"
  }

  assert {
    condition = (
      alltrue([for f in aws_cloudwatch_log_metric_filter.paid_order_problem : f.metric_transformation[0].name == aws_cloudwatch_metric_alarm.paid_order_problem.metric_name])
      && aws_cloudwatch_metric_alarm.paid_order_problem.threshold == 1
    )
    error_message = "One guest who paid for nothing must alarm"
  }
}

run "stripe_key_refused" {
  command = plan

  assert {
    condition = (
      toset([for f in aws_cloudwatch_log_metric_filter.stripe_key_refused : "${f.log_group_name} ${f.pattern}"]) == toset([
        "/aws/lambda/dev-payment-intent STRIPE_KEY_REFUSED",
        "/aws/lambda/dev-mark-arrived STRIPE_KEY_REFUSED",
      ])
      && alltrue([for f in aws_cloudwatch_log_metric_filter.stripe_key_refused : f.metric_transformation[0].name == aws_cloudwatch_metric_alarm.stripe_key_refused.metric_name])
      && aws_cloudwatch_metric_alarm.stripe_key_refused.threshold == 1
    )
    error_message = "One refused Stripe key must alarm, whichever function met it"
  }
}

run "shared_sending_limits" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.marketing_quota_held.log_group_name == "/aws/lambda/dev-marketing-send"
      && aws_cloudwatch_log_metric_filter.marketing_quota_held.pattern == "MARKETING_QUOTA_HELD"
      && aws_cloudwatch_log_metric_filter.marketing_quota_held.metric_transformation[0].name == aws_cloudwatch_metric_alarm.marketing_quota_held.metric_name
      && aws_cloudwatch_metric_alarm.marketing_quota_held.threshold == 1
    )
    error_message = "Campaigns held back by the SES quota must alarm"
  }

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.sms_platform_limit.log_group_name == "/aws/lambda/dev-notification"
      && aws_cloudwatch_log_metric_filter.sms_platform_limit.pattern == "platform_limit"
      && aws_cloudwatch_log_metric_filter.sms_platform_limit.metric_transformation[0].name == aws_cloudwatch_metric_alarm.sms_platform_limit.metric_name
      && aws_cloudwatch_metric_alarm.sms_platform_limit.threshold == 1
    )
    error_message = "SMS stopped by the monthly limit must alarm"
  }

  # A limit met on and off through the day is one email, not one each time.
  assert {
    condition = alltrue([
      for a in [aws_cloudwatch_metric_alarm.marketing_quota_held, aws_cloudwatch_metric_alarm.sms_platform_limit] :
      a.period * a.evaluation_periods == 86400 && a.datapoints_to_alarm == 1
    ])
    error_message = "The alarm must stay on for a day after the limit was last met"
  }
}

run "problems_only" {
  command = plan

  assert {
    condition = alltrue([
      for a in [
        aws_cloudwatch_metric_alarm.paid_order_problem,
        aws_cloudwatch_metric_alarm.stripe_key_refused,
        aws_cloudwatch_metric_alarm.marketing_quota_held,
        aws_cloudwatch_metric_alarm.sms_platform_limit,
      ] : a.alarm_actions == toset([var.alert_topic_arn]) && a.ok_actions == null
    ])
    error_message = "These alarms email the operators when something is wrong, never when it is over"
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

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.gift_card_debit_stuck.log_group_name == "/aws/lambda/dev-gift-cards"
      && aws_cloudwatch_log_metric_filter.gift_card_debit_stuck.pattern == "GIFT_CARD_DEBIT_STUCK"
      && aws_cloudwatch_log_metric_filter.gift_card_debit_stuck.metric_transformation[0].name == aws_cloudwatch_metric_alarm.gift_card_reverse_failed.metric_name
    )
    error_message = "A debit the nightly job can't settle must raise the same alarm"
  }
}
