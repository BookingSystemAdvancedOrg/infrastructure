# Blue/green releases for every container-image Lambda.
#
# How a release works (driven by ci/lambda-release.sh, called from the app
# repos' pipelines and from this repo's pipeline after an apply):
#   1. new code lands on $LATEST and is published as version N (green)
#   2. a CodeDeploy deployment shifts the "live" alias from the current
#      version (blue) to N, using aws_codedeploy_deployment_config.lambda:
#        prod - 10% for 5 minutes, then 100%
#        dev  - all at once (no alarms in dev - see var.rollback_alarms_enabled)
#   3. prod only: while traffic shifts, CodeDeploy watches that function's
#      error alarm and the shared throttle alarm below; if either goes into
#      ALARM the alias is moved back to blue automatically and the release
#      fails. In every environment a deployment that fails outright is
#      rolled back too.
#   4. the release script emails the outcome (success / rolled back) to the
#      platform alerts topic
#
# Terraform owns the CodeDeploy plumbing only - it never moves an alias
# (see compute/lambda/*/alias.tf).

data "aws_caller_identity" "current" {}

locals {
  prefix     = var.environment == "prod" ? "" : "${var.environment}-"
  shift_name = var.traffic_shift_type == "AllAtOnce" ? "all-at-once" : "${var.traffic_shift_type == "TimeBasedCanary" ? "canary" : "linear"}-${var.traffic_shift_percentage}pct-${var.traffic_shift_interval_minutes}min"

  # Alarms cost money per month whether or not anything is deployed, so
  # they exist only where they protect real users (prod).
  alarmed_functions = var.rollback_alarms_enabled ? var.functions : {}
}

resource "aws_codedeploy_app" "lambda" {
  name             = "${local.prefix}lambda-releases"
  compute_platform = "Lambda"

  tags = {
    Environment = var.environment
  }
}

# How traffic moves from blue to green (custom, so the canary/linear
# percentage and interval are set from config.tf).
resource "aws_codedeploy_deployment_config" "lambda" {
  deployment_config_name = "${local.prefix}lambda-${local.shift_name}"
  compute_platform       = "Lambda"

  traffic_routing_config {
    type = var.traffic_shift_type

    dynamic "time_based_canary" {
      for_each = var.traffic_shift_type == "TimeBasedCanary" ? [1] : []
      content {
        percentage = var.traffic_shift_percentage
        interval   = var.traffic_shift_interval_minutes
      }
    }

    dynamic "time_based_linear" {
      for_each = var.traffic_shift_type == "TimeBasedLinear" ? [1] : []
      content {
        percentage = var.traffic_shift_percentage
        interval   = var.traffic_shift_interval_minutes
      }
    }
  }

  # Configs can't be changed in place; the replacement must exist before the
  # deployment groups are pointed at it.
  lifecycle {
    create_before_destroy = true
  }
}

# ---------- service role ----------

resource "aws_iam_role" "codedeploy" {
  name = "${local.prefix}lambda-releases-codedeploy-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "codedeploy.amazonaws.com" }
        Action    = "sts:AssumeRole"
        Condition = {
          StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
        }
      }
    ]
  })

  tags = {
    Environment = var.environment
  }
}

# AWS-managed: read/update aliases, read alarms, publish to SNS - exactly
# what a Lambda traffic shift needs.
resource "aws_iam_role_policy_attachment" "codedeploy" {
  role       = aws_iam_role.codedeploy.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSCodeDeployRoleForLambdaLimited"
}

# ---------- rollback alarms ----------
#
# Errors per function, on the "live" alias only (dimension Resource =
# <fn>:live), so they measure exactly the traffic being shifted: a plain
# count, or with error_rate_alarm = true a rate (metric math, billed per
# metric). Throttles are one alarm for the whole account: they mean Lambda
# concurrency has run out, whichever function hits it first. 1-minute periods
# so they can fire inside the canary window. Missing data (no traffic) counts
# as healthy - a quiet function is not a broken one.

resource "aws_cloudwatch_metric_alarm" "error_rate" {
  for_each = local.alarmed_functions

  alarm_name          = "${each.key}-live-error-rate" # kept: a new name replaces the alarm
  alarm_description   = each.value.error_rate_alarm ? "Error rate on ${each.key}:live above ${var.error_rate_threshold_percent}% (with at least ${var.min_errors} errors in a minute). Fails/rolls back a release in progress." : "At least ${var.min_errors} errors in a minute on ${each.key}:live. Fails/rolls back a release in progress."
  comparison_operator = each.value.error_rate_alarm ? "GreaterThanThreshold" : "GreaterThanOrEqualToThreshold"
  threshold           = each.value.error_rate_alarm ? var.error_rate_threshold_percent : var.min_errors
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  namespace   = each.value.error_rate_alarm ? null : "AWS/Lambda"
  metric_name = each.value.error_rate_alarm ? null : "Errors"
  statistic   = each.value.error_rate_alarm ? null : "Sum"
  period      = each.value.error_rate_alarm ? null : 60
  dimensions = each.value.error_rate_alarm ? null : {
    FunctionName = each.key
    Resource     = "${each.key}:${each.value.alias_name}"
  }

  dynamic "metric_query" {
    for_each = each.value.error_rate_alarm ? [1] : []
    content {
      id          = "rate"
      expression  = "IF(errors >= ${var.min_errors} AND invocations > 0, 100 * errors / invocations, 0)"
      label       = "Error rate (%)"
      return_data = true
    }
  }

  dynamic "metric_query" {
    for_each = each.value.error_rate_alarm ? { errors = "Errors", invocations = "Invocations" } : {}
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/Lambda"
        metric_name = metric_query.value
        period      = 60
        stat        = "Sum"
        dimensions = {
          FunctionName = each.key
          Resource     = "${each.key}:${each.value.alias_name}"
        }
      }
    }
  }

  tags = {
    Environment = var.environment
  }
}

resource "aws_cloudwatch_metric_alarm" "lambda_throttles" {
  count = var.rollback_alarms_enabled ? 1 : 0

  alarm_name          = "${local.prefix}lambda-throttles"
  alarm_description   = "Lambda calls are being throttled (account-wide): check which function in the Throttles metric, then the account's concurrency. Fails/rolls back any release in progress."
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 60
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = var.throttle_threshold
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

# The old per-function throttle alarms, no longer in any deployment group.
# Kept for one release on purpose: Terraform destroys a removed resource
# before it updates what used it, so removing them together with the switch
# would leave the groups pointing at missing alarms. Once this release is
# applied in prod, delete this block (and its line in tests/alarms.tftest.hcl).
resource "aws_cloudwatch_metric_alarm" "throttles" {
  for_each = local.alarmed_functions

  alarm_name          = "${each.key}-live-throttles"
  alarm_description   = "${each.key}:live is being throttled. Fails/rolls back a release in progress."
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 60
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = var.throttle_threshold
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  dimensions = {
    FunctionName = each.key
    Resource     = "${each.key}:${each.value.alias_name}"
  }

  tags = {
    Environment = var.environment
  }
}

# ---------- one deployment group per function ----------

resource "aws_codedeploy_deployment_group" "this" {
  for_each = var.functions

  app_name               = aws_codedeploy_app.lambda.name
  deployment_group_name  = each.key
  service_role_arn       = aws_iam_role.codedeploy.arn
  deployment_config_name = aws_codedeploy_deployment_config.lambda.id

  deployment_style {
    deployment_type   = "BLUE_GREEN"
    deployment_option = "WITH_TRAFFIC_CONTROL"
  }

  auto_rollback_configuration {
    enabled = true
    events  = var.rollback_alarms_enabled ? ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"] : ["DEPLOYMENT_FAILURE"]
  }

  dynamic "alarm_configuration" {
    for_each = var.rollback_alarms_enabled ? [1] : []
    content {
      enabled = true
      alarms = [
        aws_cloudwatch_metric_alarm.error_rate[each.key].alarm_name,
        aws_cloudwatch_metric_alarm.lambda_throttles[0].alarm_name,
      ]
    }
  }

  tags = {
    Environment = var.environment
  }
}

# ---------- missing permissions (every function, one alarm) ----------
#
# AWS refusing one of our own calls is always a bug in this repo's IAM, never
# a guest's doing, and the handlers catch it (a 503, an email not sent), so
# Lambda Errors never shows it. One shared metric keeps this at one alarm.

resource "aws_cloudwatch_log_metric_filter" "access_denied" {
  for_each = var.functions

  name           = "${each.key}-access-denied"
  log_group_name = "/aws/lambda/${each.key}"
  pattern        = "?AccessDenied ?\"not authorized to perform\""

  metric_transformation {
    name      = "AccessDenied"
    namespace = "Booqy/${var.environment}"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "access_denied" {
  alarm_name          = "${local.prefix}lambda-access-denied"
  alarm_description   = "AWS refused a call from one of the Lambdas: its role misses a permission, so a feature is broken for everyone (an email not sent, something not saved). Search all /aws/lambda/ log groups for AccessDenied; the message names the role, action and resource. Fix it in security/iam."
  namespace           = "Booqy/${var.environment}"
  metric_name         = "AccessDenied"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}
