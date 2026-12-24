# Catering (issue 5, M2-M5): settings shared by several catering functions,
# the signing alarms and the daily BankID certificate check. The functions, roles and routes
# themselves are in config.tf and their modules.

locals {
  # Per-object Object Lock for signed/ (and invoices/) in the documents
  # bucket, set by the writer (the bucket has no default lock, C7):
  # prod COMPLIANCE for 7 years rounded up to the end of that calendar year
  # (Bokföringslagen counts from the end of the year), dev GOVERNANCE for
  # 1 day so test data can still be cleaned up.
  catering_document_lock_env = {
    DOCUMENT_LOCK_MODE     = var.env == "prod" ? "COMPLIANCE" : "GOVERNANCE"
    DOCUMENT_LOCK_DAYS     = var.env == "prod" ? "2557" : "1"
    DOCUMENT_LOCK_YEAR_END = var.env == "prod" ? "true" : "false"
  }

  # Catering functions whose crash means a guest or the restaurant is stuck
  # (no offer PDF, no signature, no reminder or expiry, no payment recorded).
  catering_alarm_functions = {
    "catering-offer"          = module.catering_offer_fn.function_name
    "catering-customer"       = module.catering_customer_fn.function_name
    "catering-document"       = module.catering_document_fn.function_name
    "catering-lifecycle"      = module.catering_lifecycle_fn.function_name
    "catering-stripe-webhook" = module.catering_stripe_webhook_fn.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "catering_errors" {
  for_each = local.catering_alarm_functions

  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}${each.key}-errors"
  alarm_description = "${each.key} crashed (Lambda errors). Catering requests may be stuck: check the ${each.key} logs."
  namespace         = "AWS/Lambda"
  metric_name       = "Errors"
  dimensions        = { FunctionName = each.value }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }
}

# BankID's RP API is down or refuses Booqy's RP certificate: the
# owner can't send or sign offers and guests can't sign (both answer 503
# signing_unavailable and log SIGNING_UNAVAILABLE).
resource "aws_cloudwatch_log_metric_filter" "catering_signing_unavailable" {
  for_each = {
    offer    = module.catering_offer_fn.function_name
    customer = module.catering_customer_fn.function_name
  }

  name           = "${var.env == "prod" ? "" : "${var.env}-"}catering-${each.key}-signing-unavailable"
  log_group_name = "/aws/lambda/${each.value}"
  pattern        = "SIGNING_UNAVAILABLE"

  metric_transformation {
    name          = "CateringSigningUnavailable"
    namespace     = "Booqy/${var.env}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "catering_signing_unavailable" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}catering-signing-unavailable"
  alarm_description = "Catering signing failed: BankID's RP API could not be reached or refused Booqy's certificate (check the signing-provider secret and BankID's status page; the catering-offer and catering-customer logs say which call)."
  namespace         = "Booqy/${var.env}"
  metric_name       = "CateringSigningUnavailable"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }

  depends_on = [aws_cloudwatch_log_metric_filter.catering_signing_unavailable]
}

# One lost status poll (a reset, a timeout, a 5xx from BankID) while someone
# signs is normal: the page polls again and the handlers log
# BANKID_TRANSIENT. Three in 5 minutes is BankID failing in the middle of
# signing. A refused certificate or a failed start is SIGNING_UNAVAILABLE
# above, at the first one.
resource "aws_cloudwatch_log_metric_filter" "catering_bankid_transient" {
  for_each = {
    offer    = module.catering_offer_fn.function_name
    customer = module.catering_customer_fn.function_name
  }

  name           = "${var.env == "prod" ? "" : "${var.env}-"}catering-${each.key}-bankid-transient"
  log_group_name = "/aws/lambda/${each.value}"
  pattern        = "BANKID_TRANSIENT"

  metric_transformation {
    name          = "CateringBankIdTransient"
    namespace     = "Booqy/${var.env}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "catering_bankid_transient" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}catering-bankid-transient"
  alarm_description = "BankID did not answer at least 3 status polls in 5 minutes while an offer was being signed, so the signature may not complete. Check BankID's status page, then the catering-offer and catering-customer logs for BANKID_TRANSIENT."
  namespace         = "Booqy/${var.env}"
  metric_name       = "CateringBankIdTransient"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 3
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }

  depends_on = [aws_cloudwatch_log_metric_filter.catering_bankid_transient]
}

# The webhook answers 5xx (and logs SIGNING_WEBHOOK_FAILED) when it
# could not process a provider callback it verified, so the provider retries;
# a crash shows as a Lambda error. Either means signatures may not reach the
# request, so someone has to look. Rejected (unverified) callbacks are not
# counted here: they are expected noise from scanners.
resource "aws_cloudwatch_log_metric_filter" "catering_signing_webhook_failed" {
  name           = "${var.env == "prod" ? "" : "${var.env}-"}catering-signing-webhook-failed"
  log_group_name = "/aws/lambda/${module.catering_signing_webhook_fn.function_name}"
  pattern        = "SIGNING_WEBHOOK_FAILED"

  metric_transformation {
    name          = "CateringSigningWebhookFailed"
    namespace     = "Booqy/${var.env}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "catering_signing_webhook_failed" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}catering-signing-webhook-failed"
  alarm_description = "The catering signing webhook could not process a verified provider callback (the provider retries). Signatures may not reach the request: check the catering-signing-webhook logs."
  namespace         = "Booqy/${var.env}"
  metric_name       = "CateringSigningWebhookFailed"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }

  depends_on = [aws_cloudwatch_log_metric_filter.catering_signing_webhook_failed]
}

resource "aws_cloudwatch_metric_alarm" "catering_signing_webhook_errors" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}catering-signing-webhook-errors"
  alarm_description = "The catering signing webhook Lambda crashed. Provider callbacks are retried by the provider, but signatures may not reach the request: check the catering-signing-webhook logs."
  namespace         = "AWS/Lambda"
  metric_name       = "Errors"
  dimensions        = { FunctionName = module.catering_signing_webhook_fn.function_name }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }
}

# The notification Lambda could not reach the restaurant owner (neither SMS
# nor e-mail) about a catering request, offer or countersignature, so the
# request would sit unseen. The Lambda logs a line containing the term
# CATERING_OWNER_NOT_NOTIFIED (text log format, so a plain term pattern, not a
# JSON pattern); someone has to contact the restaurant.
resource "aws_cloudwatch_log_metric_filter" "catering_owner_not_notified" {
  name           = "${var.env == "prod" ? "" : "${var.env}-"}catering-owner-not-notified"
  log_group_name = "/aws/lambda/${module.notification_fn.function_name}"
  pattern        = "CATERING_OWNER_NOT_NOTIFIED"

  metric_transformation {
    name          = "CateringOwnerNotNotified"
    namespace     = "Booqy/${var.env}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "catering_owner_not_notified" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}catering-owner-not-notified"
  alarm_description = "The restaurant owner could not be notified (SMS and e-mail both failed) about a catering request, offer or countersignature. Contact the restaurant: check the notification logs for CATERING_OWNER_NOT_NOTIFIED."
  namespace         = "Booqy/${var.env}"
  metric_name       = "CateringOwnerNotNotified"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }

  depends_on = [aws_cloudwatch_log_metric_filter.catering_owner_not_notified]
}

# Daily BankID certificate check. catering-lifecycle reads the
# signing-provider secret, publishes the days left on the RP certificate as
# Booqy/<env> BankIdCertDaysLeft and returns. It runs through the "live"
# alias with the catering scheduler role, whose policy already allows
# lambda:InvokeFunction on the function and its qualifiers (alias), and
# sqs:SendMessage on the scheduler DLQ.
resource "aws_scheduler_schedule" "bankid_cert_check" {
  name                         = "${var.env == "prod" ? "" : "${var.env}-"}bankid-cert-check"
  group_name                   = module.scheduler_invoke_catering_lifecycle_role.schedule_group_name
  schedule_expression          = "cron(0 6 * * ? *)"
  schedule_expression_timezone = "Europe/Stockholm"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = module.catering_lifecycle_fn.alias_arn
    role_arn = module.scheduler_invoke_catering_lifecycle_role.role_arn
    input    = jsonencode({ action = "cert_check" })

    retry_policy {
      maximum_retry_attempts       = 2
      maximum_event_age_in_seconds = 3600
    }

    dead_letter_config {
      arn = module.dead_letter.scheduled_invocation_dlq_arn
    }
  }
}

# Booqy's BankID RP certificate (from SEB) expires within 30 days: without
# a renewed one no offer can be signed. No datapoint (no certificate set
# yet, or the simulator) is not an alarm; dev reports the bundled test
# certificate (valid to 2029-05-28). No ok_actions: the first evaluation
# (INSUFFICIENT_DATA to OK) would otherwise mail the alerts topic.
resource "aws_cloudwatch_metric_alarm" "bankid_cert_expiring" {
  alarm_name        = "${var.env == "prod" ? "" : "${var.env}-"}bankid-cert-expiring"
  alarm_description = "Booqy's BankID RP certificate expires in less than 30 days. Renew via SEB: order a new certificate with BankID Keygen, then install it with scripts/bankid-install-cert.sh (docs/PLATFORM-SETUP.md)."
  namespace         = "Booqy/${var.env}"
  metric_name       = "BankIdCertDaysLeft"

  statistic           = "Minimum"
  period              = 86400
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = 30
  treat_missing_data  = "notBreaching"

  alarm_actions = [module.alerts.topic_arn]

  tags = {
    Environment = var.env
  }
}
