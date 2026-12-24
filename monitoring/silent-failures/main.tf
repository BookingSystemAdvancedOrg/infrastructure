# Failures that no other alarm sees: the Cognito triggers (zips from this repo,
# so no CodeDeploy canary and not in module.lambda_releases) and functions that
# handle their own error, which keeps Lambda Errors at 0.

locals {
  cognito_triggers = merge(var.account_email_function_names, {
    pre-token-generation = var.pre_token_generation_function_name
  })
}

# --- Cognito triggers -----------------------------------------------------------------------

# Not "any error": the trigger raises on purpose for an account without a
# tenant or role, and that counts as a Lambda error too. Broken code fails
# every login, so at least 3 errors and half of all calls.
resource "aws_cloudwatch_metric_alarm" "pre_token_generation_error_rate" {
  alarm_name          = "${var.pre_token_generation_function_name}-error-rate"
  alarm_description   = "At least half of all restaurant logins and token refreshes fail in the pre-token-generation trigger (3 or more in 5 minutes). Check its logs: 'refusing tokens' is an account without tenant or role, anything else is a fault that locks restaurants out."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 50
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "rate"
    expression  = "IF(errors >= 3 AND invocations > 0, 100 * errors / invocations, 0)"
    label       = "Error rate (%)"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = { errors = "Errors", invocations = "Invocations" }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/Lambda"
        metric_name = metric_query.value
        period      = 300
        stat        = "Sum"
        dimensions  = { FunctionName = var.pre_token_generation_function_name }
      }
    }
  }

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_metric_alarm" "account_email_errors" {
  for_each = var.account_email_function_names

  alarm_name        = "${each.value}-errors"
  alarm_description = "The ${each.key} account email trigger failed: an invitation, password reset or code was not sent. Check the ${each.value} logs."
  namespace         = "AWS/Lambda"
  metric_name       = "Errors"
  dimensions        = { FunctionName = each.value }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_metric_alarm" "cognito_trigger_throttles" {
  for_each = local.cognito_triggers

  alarm_name        = "${each.value}-throttles"
  alarm_description = "${each.value} was throttled, so Cognito refused a login, refresh or account email. Check the account's Lambda concurrency."
  namespace         = "AWS/Lambda"
  metric_name       = "Throttles"
  dimensions        = { FunctionName = each.value }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

# --- "Boka en demo" on the public page ------------------------------------------------------

# The function answers a failed send with 502 on its Function URL: Lambda
# Errors stays 0 (same as the Stripe webhooks, stripe-webhook-alarms.tf).
resource "aws_cloudwatch_metric_alarm" "demo_request_5xx" {
  count = var.demo_request_enabled ? 1 : 0

  alarm_name        = "${var.demo_request_function_name}-url-5xx"
  alarm_description = "A demo request from the public page was not emailed to Booqy; the visitor saw an error. Check the demo-request logs and the SES identity."
  namespace         = "AWS/Lambda"
  metric_name       = "Url5xxCount"
  dimensions        = { FunctionName = var.demo_request_function_name }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

# --- marketing-send -------------------------------------------------------------------------

# marketing-send catches a failing campaign so the others still go out, and
# logs MARKETING_SEND_RUN_FAILED (text log format: a plain term pattern). It
# runs every 2 minutes and the next run resumes, so one hiccup is fine; 3 in
# 10 minutes is a campaign that is stuck.
resource "aws_cloudwatch_log_metric_filter" "marketing_send_run_failed" {
  name           = "${var.marketing_send_function_name}-run-failed"
  log_group_name = "/aws/lambda/${var.marketing_send_function_name}"
  pattern        = "MARKETING_SEND_RUN_FAILED"

  metric_transformation {
    name          = "MarketingSendRunFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "marketing_send_run_failed" {
  alarm_name        = "${var.marketing_send_function_name}-run-failed"
  alarm_description = "A marketing campaign keeps failing and stays in 'sending' (3 failed runs in 10 minutes). Check the marketing-send logs for MARKETING_SEND_RUN_FAILED."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "MarketingSendRunFailed"

  statistic           = "Sum"
  period              = 600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 3
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.marketing_send_run_failed]
}

# --- marketing-sync -------------------------------------------------------------------------

# Two paid orders on one discount code. The checkout holds a code for one
# order, so this never happens in normal use; a retry of the same order does
# not log it. Text log format: a plain term pattern.
resource "aws_cloudwatch_log_metric_filter" "marketing_code_used_twice" {
  name           = "${var.marketing_sync_function_name}-code-used-twice"
  log_group_name = "/aws/lambda/${var.marketing_sync_function_name}"
  pattern        = "code_used_twice"

  metric_transformation {
    name          = "MarketingCodeUsedTwice"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "marketing_code_used_twice" {
  alarm_name        = "${var.marketing_sync_function_name}-code-used-twice"
  alarm_description = "Two paid orders used the same discount code, so the restaurant gave the discount twice. Search the marketing-sync logs for code_used_twice (tenant, code and order), tell the restaurant, and check the hold on codes in the checkout (payment-intent)."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "MarketingCodeUsedTwice"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.marketing_code_used_twice]
}

# --- Orders paid too late -------------------------------------------------------------------

# The guest paid, but the order is gone or its day has passed. Nothing is
# refunded by itself, so a person must act on each one.
resource "aws_cloudwatch_log_metric_filter" "paid_order_problem" {
  for_each = var.order_payment_function_names

  name           = "${each.value}-paid-order-problem"
  log_group_name = "/aws/lambda/${each.value}"
  pattern        = "?PAID_ORDER_MISSING ?PAID_ORDER_LATE"

  metric_transformation {
    name          = "PaidOrderProblem"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "paid_order_problem" {
  alarm_name        = "${var.environment == "prod" ? "" : "${var.environment}-"}paid-order-problem"
  alarm_description = "A guest paid for an order that is gone (PAID_ORDER_MISSING) or whose day has passed (PAID_ORDER_LATE). Search the webhook-payment-intent and get-order logs for the term, then have the restaurant refund the guest."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "PaidOrderProblem"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.paid_order_problem]
}

# The checkout took money from a gift card for an order that was never placed,
# and giving it back failed. No job repeats it, so a person must act.
resource "aws_cloudwatch_log_metric_filter" "gift_card_reverse_failed" {
  name           = "${var.checkout_function_name}-gift-card-reverse-failed"
  log_group_name = "/aws/lambda/${var.checkout_function_name}"
  pattern        = "reverse_failed"

  metric_transformation {
    name          = "GiftCardReverseFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "gift_card_reverse_failed" {
  alarm_name        = "${var.environment == "prod" ? "" : "${var.environment}-"}gift-card-reverse-failed"
  alarm_description = "A gift card may still be debited for an order that does not exist. Search the payment-intent logs for reverse_failed, take the orderId, and check the card's transactions for a redemption without a return."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "GiftCardReverseFailed"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.gift_card_reverse_failed]
}
