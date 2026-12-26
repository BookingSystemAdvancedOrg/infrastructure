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

# --- Paid, but nothing to show for it -------------------------------------------------------

# The guest paid, but the order, ticket order or gift card is gone, or the
# order's day has passed. Nothing is refunded by itself, so a person must act
# on each one.
resource "aws_cloudwatch_log_metric_filter" "paid_order_problem" {
  for_each = var.order_payment_function_names

  name           = "${each.value}-paid-order-problem"
  log_group_name = "/aws/lambda/${each.value}"
  pattern        = "?PAID_ORDER_MISSING ?PAID_ORDER_LATE ?PAID_TICKET_MISSING ?PAID_GIFT_CARD_MISSING"

  metric_transformation {
    name          = "PaidOrderProblem"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "paid_order_problem" {
  alarm_name        = "${var.environment == "prod" ? "" : "${var.environment}-"}paid-order-problem"
  alarm_description = "A guest paid and got nothing: an order that is gone (PAID_ORDER_MISSING) or whose day has passed (PAID_ORDER_LATE), event tickets (PAID_TICKET_MISSING) or a gift card (PAID_GIFT_CARD_MISSING) that is gone or was paid with another amount. Booqy: search the webhook-payment-intent, get-order, events-tickets and gift-cards logs for the term, then have the restaurant refund the guest in its Stripe account."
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

# The checkout took money from a gift card for an order that was never placed.
# The gift-cards nightly job gives it back; it logs GIFT_CARD_DEBIT_STUCK only
# for a debit it can't settle, so a person must act.
resource "aws_cloudwatch_log_metric_filter" "gift_card_debit_stuck" {
  name           = "${var.gift_cards_function_name}-debit-stuck"
  log_group_name = "/aws/lambda/${var.gift_cards_function_name}"
  pattern        = "GIFT_CARD_DEBIT_STUCK"

  metric_transformation {
    name          = "GiftCardReverseFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

# Same metric: the application released before the nightly job logged this at
# the checkout, with nothing to repeat it. Newer code never logs the term.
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
  alarm_description = "A gift card may still be debited for an order that does not exist. Search the gift-cards logs for GIFT_CARD_DEBIT_STUCK: txId is order-<orderId>. reason credit_failed: the nightly job could not give it back (the warning before it says why). order_pending: the order has waited for payment for a week. card_void: the card was refunded meanwhile, so the restaurant must pay the guest the redeemed part another way."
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

  depends_on = [
    aws_cloudwatch_log_metric_filter.gift_card_debit_stuck,
    aws_cloudwatch_log_metric_filter.gift_card_reverse_failed,
  ]
}

# --- Stripe refuses the platform key --------------------------------------------------------

# shared/stripe_client read the key again and Stripe still answered 401. The
# functions treat it as "try later", so Lambda Errors can stay at 0 while no
# restaurant can take a payment.
resource "aws_cloudwatch_log_metric_filter" "stripe_key_refused" {
  for_each = var.stripe_function_names

  name           = "${each.value}-stripe-key-refused"
  log_group_name = "/aws/lambda/${each.value}"
  pattern        = "STRIPE_KEY_REFUSED"

  metric_transformation {
    name          = "StripeKeyRefused"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "stripe_key_refused" {
  alarm_name        = "${var.environment == "prod" ? "" : "${var.environment}-"}stripe-key-refused"
  alarm_description = "Stripe refuses Booqy's platform key, so payments, fees and refunds fail for every restaurant. Booqy: check in the Stripe Dashboard whether the key was rolled or revoked, then put the current key in the Secrets Manager secret stripe/api-key (dev-stripe/api-key in dev). The functions read the new key by themselves. Search the logs for STRIPE_KEY_REFUSED to see which functions met it."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "StripeKeyRefused"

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

  depends_on = [aws_cloudwatch_log_metric_filter.stripe_key_refused]
}

# --- Shared sending limits ------------------------------------------------------------------

# Both limits are the AWS account's, shared by every restaurant. The messages
# are held or sent another way, so nothing fails. A day-long window: a limit
# that is met now and then through the day sends one email, not one each time.
resource "aws_cloudwatch_log_metric_filter" "marketing_quota_held" {
  name           = "${var.marketing_send_function_name}-quota-held"
  log_group_name = "/aws/lambda/${var.marketing_send_function_name}"
  pattern        = "MARKETING_QUOTA_HELD"

  metric_transformation {
    name          = "MarketingQuotaHeld"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "marketing_quota_held" {
  alarm_name        = "${var.marketing_send_function_name}-quota-held"
  alarm_description = "Marketing campaigns are paused because they reached their share of the account's 24-hour SES quota; the rest is kept for booking confirmations. They go on by themselves as the quota frees up, but late. Booqy: ask AWS for a higher SES sending quota (Service Quotas, SES, daily sending quota)."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "MarketingQuotaHeld"

  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 24
  datapoints_to_alarm = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.marketing_quota_held]
}

resource "aws_cloudwatch_log_metric_filter" "sms_platform_limit" {
  name           = "${var.notification_function_name}-sms-platform-limit"
  log_group_name = "/aws/lambda/${var.notification_function_name}"
  pattern        = "platform_limit"

  metric_transformation {
    name          = "SmsPlatformLimit"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "sms_platform_limit" {
  alarm_name        = "${var.notification_function_name}-sms-platform-limit"
  alarm_description = "Booqy has used 90% of the AWS account's monthly SMS limit: guests of every restaurant now get an email instead of an SMS, for the rest of the month (UTC). Booqy: ask AWS for a higher SMS limit (support case, SMS Spend Limit Increase), then raise sms_monthly_spend_limit_usd in the tfvars file. The restaurants can do nothing about it."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "SmsPlatformLimit"

  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 24
  datapoints_to_alarm = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.sms_platform_limit]
}
