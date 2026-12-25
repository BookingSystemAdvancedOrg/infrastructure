# Alerting for the platform's asynchronous failure paths (dead-letter queues
# in storage/sqs/dead-letter). Two sources publish to one SNS topic (email):
#
#   1. dlq-replay, directly - when a DLQ message has failed
#      MAX_REPLAY_ATTEMPTS replays and needs a person (bug or bad data),
#      or when emails may have been lost (expired notification records).
#   2. The CloudWatch alarms below - the safety net for when the replay
#      itself isn't doing its job:
#        - a DLQ message has been sitting for more than two replay
#          intervals (replay not running, or stuck on it),
#        - the replay Lambda itself keeps erroring,
#        - the replay gave up on a message but could not email about it.
#
# Alarms deliberately don't fire on "a message arrived in a DLQ": arrivals
# are expected occasionally and the scheduled replay handles most of them
# without anyone needing to look.
#
# Messaging guardrails (bottom of the file): the account's SMS spend limit
# with an alarm before it is reached, and SES reputation alarms - a bounce
# or complaint rate that keeps rising gets the account's email paused by
# AWS, for every restaurant at once.

data "aws_caller_identity" "current" {}

locals {
  prefix = var.environment == "prod" ? "" : "${var.environment}-"
  # Two full replay cycles plus 10 minutes of slack, in seconds, capped at
  # 6 h so the alarm fires while stream records can still be read back.
  stuck_after_seconds = min(var.replay_interval_minutes * 60 * 2 + 600, 21600)
}

# No alarm in this repo sets ok_actions (owner 2026-12-24): a new alarm goes
# from INSUFFICIENT_DATA to OK, so each release that adds alarms would email
# one "OK" per alarm. An email from this topic means something is wrong.
resource "aws_sns_topic" "alerts" {
  name = "${local.prefix}platform-alerts"

  tags = {
    Environment = var.environment
  }
}

# Same-account principals (the replay Lambda's role) publish via their own
# IAM policy; CloudWatch alarms in this account publish via the second
# statement, scoped to alarms in this account.
resource "aws_sns_topic_policy" "alerts" {
  arn = aws_sns_topic.alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowAccountPrincipals"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = ["sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes"]
        Resource  = "${aws_sns_topic.alerts.arn}"
      },
      {
        Sid       = "AllowCloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = "${aws_sns_topic.alerts.arn}"
        Condition = {
          ArnLike = { "aws:SourceArn" = "arn:aws:cloudwatch:${var.region}:${data.aws_caller_identity.current.account_id}:alarm:*" }
        }
      },
      {
        # EventBridge rules in this account (own domains: a domain workflow
        # that timed out or was aborted).
        Sid       = "AllowEventBridgeRules"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = "${aws_sns_topic.alerts.arn}"
        Condition = {
          ArnLike = { "aws:SourceArn" = "arn:aws:events:${var.region}:${data.aws_caller_identity.current.account_id}:rule/*" }
        }
      }
    ]
  })
}

# Each address gets a confirmation email from AWS after the first apply and
# receives nothing until the link in it is clicked.
resource "aws_sns_topic_subscription" "email" {
  for_each = toset(var.alert_emails)

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_cloudwatch_metric_alarm" "dlq_stuck" {
  for_each = var.dlq_queue_names

  alarm_name        = "${each.value}-stuck"
  alarm_description = "A message has been in ${each.value} for more than two replay intervals - dlq-replay is not clearing it. Check the replay Lambda's logs."
  namespace         = "AWS/SQS"
  metric_name       = "ApproximateAgeOfOldestMessage"
  dimensions        = { QueueName = each.value }

  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = local.stuck_after_seconds
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

# Two of three replay intervals: one failed run is retried by Lambda and
# redone by the next run.
resource "aws_cloudwatch_metric_alarm" "replay_errors" {
  alarm_name        = "${local.prefix}dlq-replay-errors"
  alarm_description = "The dlq-replay Lambda itself failed in two of the last three replay intervals (${var.replay_interval_minutes} minutes each) - failed background work is not being redelivered. Check its logs."
  namespace         = "AWS/Lambda"
  metric_name       = "Errors"
  dimensions        = { FunctionName = var.replay_function_name }

  statistic           = "Sum"
  period              = var.replay_interval_minutes * 60
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

# The replay emails once when it gives up on a message, then parks it. If that
# one email cannot be sent it logs escalation_failed (text log format: a plain
# term pattern), and this alarm is the only sign of the parked message.
resource "aws_cloudwatch_log_metric_filter" "replay_escalation_failed" {
  name           = "${var.replay_function_name}-escalation-failed"
  log_group_name = "/aws/lambda/${var.replay_function_name}"
  pattern        = "escalation_failed"

  metric_transformation {
    name          = "DlqReplayEscalationFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "replay_escalation_failed" {
  alarm_name        = "${var.replay_function_name}-escalation-failed"
  alarm_description = "dlq-replay gave up on a message and could not email about it. Search its logs for escalation_failed: the line names the queue and messageId. The message stays parked in that queue until it expires (14 days)."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "DlqReplayEscalationFailed"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.replay_escalation_failed]
}

# --- messaging guardrails -------------------------------------------------------

# Account-wide SMS settings in this region, managed only when the
# environment sets sms_monthly_spend_limit_usd (otherwise the account's
# current settings are left as they are). monthly_spend_limit can't exceed
# the account's SMS quota (new accounts: 1 USD) - raise the quota with an
# AWS support case first, then this variable. When the limit is reached SNS
# stops sending SMS for the rest of the month (the e-mails still go out).
resource "aws_sns_sms_preferences" "this" {
  count = var.sms_monthly_spend_limit_usd == null ? 0 : 1

  monthly_spend_limit = var.sms_monthly_spend_limit_usd
  default_sms_type    = "Transactional"

  # Delivery status logs: SNS writes one CloudWatch line per SMS (failures
  # always, successes at the sampling rate) to the two log groups below.
  # A Publish that succeeds only means SNS accepted the message - the
  # carrier's answer (delivered, blocked, spend limit, unknown number) is
  # only in these logs.
  delivery_status_iam_role_arn          = var.sms_delivery_logging ? aws_iam_role.sms_delivery_logs[0].arn : null
  delivery_status_success_sampling_rate = var.sms_delivery_logging ? tostring(var.sms_delivery_success_sampling_rate) : null
}

# SNS picks these names itself; creating them here sets the retention. The
# lines hold the guest's phone number, so they're kept 14 days only.
resource "aws_cloudwatch_log_group" "sms_delivery" {
  for_each = var.sms_delivery_logging && var.sms_monthly_spend_limit_usd != null ? toset(["", "/Failure"]) : toset([])

  name              = "sns/${var.region}/${data.aws_caller_identity.current.account_id}/DirectPublishToPhoneNumber${each.key}"
  retention_in_days = 14

  tags = {
    Environment = var.environment
  }
}

# The role SNS assumes to write those logs - only for SNS in this account,
# and only into the two delivery log groups.
resource "aws_iam_role" "sms_delivery_logs" {
  count = var.sms_delivery_logging && var.sms_monthly_spend_limit_usd != null ? 1 : 0

  name = "${local.prefix}sns-sms-delivery-logs"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "sns.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy" "sms_delivery_logs" {
  count = length(aws_iam_role.sms_delivery_logs)

  name = "write-sms-delivery-logs"
  role = aws_iam_role.sms_delivery_logs[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:PutMetricFilter",
        "logs:PutRetentionPolicy",
      ]
      Resource = [
        "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:sns/${var.region}/${data.aws_caller_identity.current.account_id}/DirectPublishToPhoneNumber*",
      ]
    }]
  })
}

# Any SMS the carrier didn't deliver raises the platform alert (e-mail).
resource "aws_cloudwatch_log_metric_filter" "sms_failed" {
  count = length(aws_iam_role.sms_delivery_logs)

  name           = "${local.prefix}sms-delivery-failed"
  log_group_name = aws_cloudwatch_log_group.sms_delivery["/Failure"].name
  pattern        = "{ $.status = \"FAILURE\" }"

  metric_transformation {
    name          = "SmsDeliveryFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "sms_failed" {
  count = length(aws_iam_role.sms_delivery_logs)

  alarm_name        = "${local.prefix}sms-delivery-failed"
  alarm_description = "An SMS was not delivered. The reason (providerResponse) is in the log group sns/${var.region}/<account>/DirectPublishToPhoneNumber/Failure."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "SmsDeliveryFailed"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_metric_alarm" "sms_spend" {
  count = var.sms_monthly_spend_limit_usd == null ? 0 : 1

  alarm_name        = "${local.prefix}sms-spend-near-limit"
  alarm_description = "SMS spend this month has passed 80% of the account's monthly limit (${var.sms_monthly_spend_limit_usd} USD). At the limit SNS stops sending SMS until next month - raise the quota (support case) and sms_monthly_spend_limit_usd, or look for abuse."
  namespace         = "AWS/SNS"
  metric_name       = "SMSMonthToDateSpentUSD"

  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = var.sms_monthly_spend_limit_usd * 0.8
  treat_missing_data  = "ignore" # published only when SMS are sent: a quiet hour must not reset it and mail again

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

# AWS only raises the SMS quota once spend stays at 50% of it or more:
# this one says it is time to open the support case, well before 80%.
resource "aws_cloudwatch_metric_alarm" "sms_spend_half" {
  count = var.sms_monthly_spend_limit_usd == null ? 0 : 1

  alarm_name        = "${local.prefix}sms-spend-half-limit"
  alarm_description = "SMS spend this month has passed 50% of the account's monthly limit (${var.sms_monthly_spend_limit_usd} USD). AWS now accepts a higher quota: open a support case (SMS Spend Limit Increase) with this month's usage, then raise sms_monthly_spend_limit_usd."
  namespace         = "AWS/SNS"
  metric_name       = "SMSMonthToDateSpentUSD"

  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = var.sms_monthly_spend_limit_usd * 0.5
  treat_missing_data  = "ignore" # as sms_spend above

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

# AWS reviews an account at 5 % bounces / 0.1 % complaints and may pause
# sending at 10 % / 0.5 %. These fire well before the review level.
resource "aws_cloudwatch_metric_alarm" "ses_bounce_rate" {
  alarm_name        = "${local.prefix}ses-bounce-rate"
  alarm_description = "SES bounce rate is above 4% - AWS reviews the account at 5% and can pause email for every restaurant. Look for bookings with fake addresses."
  namespace         = "AWS/SES"
  metric_name       = "Reputation.BounceRate"

  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0.04
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_metric_alarm" "ses_complaint_rate" {
  alarm_name        = "${local.prefix}ses-complaint-rate"
  alarm_description = "SES complaint rate is above 0.08% - AWS reviews the account at 0.1% and can pause email for every restaurant."
  namespace         = "AWS/SES"
  metric_name       = "Reputation.ComplaintRate"

  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0.0008
  treat_missing_data  = "notBreaching"

  alarm_actions = ["${aws_sns_topic.alerts.arn}"]

  tags = {
    Environment = var.environment
  }
}

# Every function in the account shares one pool: when it is used up, bookings,
# logins and webhooks are throttled together. Claimed = running outside
# reservations plus everything reserved.
resource "aws_cloudwatch_metric_alarm" "lambda_concurrency" {
  alarm_name        = "${local.prefix}lambda-concurrency"
  alarm_description = "Lambda has used more than 70% of the account's ${var.lambda_concurrency_quota} concurrent executions for 3 of the last 5 minutes. At 100% every function is throttled. Find the function with the most ConcurrentExecutions (CloudWatch, AWS/Lambda, by function name) and check why it runs that much. If the traffic is real, ask AWS for a higher quota (Service Quotas, Lambda, Concurrent executions), then raise lambda_concurrency_quota in the environment's tfvars."
  namespace         = "AWS/Lambda"
  metric_name       = "ClaimedAccountConcurrency"

  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.lambda_concurrency_quota * 0.7
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = {
    Environment = var.environment
  }
}
