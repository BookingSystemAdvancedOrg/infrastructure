# Front-door alarms: what guests and restaurants hit first. The Lambda
# alarms (orchestration/lambda-releases) see a function that errors; these
# see a release that is wrong one layer up - an API Gateway integration that
# never reaches a Lambda, a route that disappeared, a CloudFront origin that
# fails - and the slow failures (p99 latency) that no
# error counter shows. All of them email the alerts topic; the CloudFront
# ones through its us-east-1 twin (see providers.tf).
#
# Thresholds are rates with a minimum request count, so one failed request
# at night does not page anyone.

# ---------- API Gateway (HTTP API) ----------

resource "aws_cloudwatch_metric_alarm" "api_5xx_rate" {
  alarm_name          = "${local.prefix}api-5xx-rate"
  alarm_description   = "More than ${var.api_5xx_threshold_percent}% of API requests (${var.api_name}) answered 5xx in 5 minutes, with at least ${var.api_min_errors} errors. A release is broken at the API or integration level (the Lambda alarms may not fire: a missing integration never invokes one). See docs/RELEASES.md."
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.api_5xx_threshold_percent
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "rate"
    expression  = "IF(errors >= ${var.api_min_errors} AND requests > 0, 100 * errors / requests, 0)"
    label       = "5xx rate (%)"
    return_data = true
  }

  metric_query {
    id = "errors"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "5xx"
      period      = 300
      stat        = "Sum"
      dimensions  = { ApiId = var.api_id }
    }
  }

  metric_query {
    id = "requests"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "Count"
      period      = 300
      stat        = "Sum"
      dimensions  = { ApiId = var.api_id }
    }
  }

  tags = {
    Environment = var.environment
  }
}

# One sign-in, booking or order route failing is far below 5% of all requests, so the
# rate above misses it. Counted from the API's access log.
resource "aws_cloudwatch_log_metric_filter" "critical_route_5xx" {
  name           = "${local.prefix}critical-route-5xx"
  log_group_name = var.api_access_log_group_name
  pattern        = "{ ($.status = \"5*\") && (${join(" || ", [for key in var.critical_route_keys : "($.routeKey = \"${key}\")"])}) }"

  metric_transformation {
    name          = "CriticalRoute5xx"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "critical_route_5xx" {
  alarm_name        = "${local.prefix}critical-route-5xx"
  alarm_description = "Sign-in, booking or ordering answered 5xx at least twice per 5 minutes, for 10 of the last 15 minutes: staff cannot sign in, guests cannot book or order, or staff cannot see it. Run the saved Logs Insights query '${aws_cloudwatch_query_definition.errors_by_route.name}' to see which route, then check that function's log. After a release, roll it back (docs/RELEASES.md)."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "CriticalRoute5xx"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 2
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.critical_route_5xx]
}

resource "aws_cloudwatch_query_definition" "errors_by_route" {
  name            = "${local.prefix}api/errors by route, last hour"
  log_group_names = [var.api_access_log_group_name]
  query_string    = <<-EOT
    # Set the time range to 1h.
    filter status like /^[45]/
    | stats count(*) as errors, latest(integrationErrorMessage) as integrationError, latest(errorMessage) as apiError by routeKey, status
    | sort errors desc
  EOT
}

# Sign-in, refresh, booking and ordering refuse far more than guests and staff
# cause by mistake: a script, or a limit that is too low. Route metrics exist
# only for routes with detailed_metrics_enabled (network/api-gateway).
resource "aws_cloudwatch_metric_alarm" "api_4xx" {
  alarm_name          = "${local.prefix}api-4xx-flood"
  alarm_description   = "Login, token refresh, booking and ordering together answered 4xx at least ${var.api_4xx_threshold} times in 5 minutes. Run the saved Logs Insights query '${aws_cloudwatch_query_definition.errors_by_route.name}' to see the route and status. 429: the route's limit is full and real users are refused too; if the traffic is real, raise that limit in network/api-gateway/variables.tf (login and refresh stay below Cognito's quota). 400, 401, 403 or 409: a script or a broken release; check that function's log, and roll back if it started with a release (docs/RELEASES.md)."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = var.api_4xx_threshold
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "refused"
    expression  = "SUM(METRICS())"
    label       = "4xx"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = var.detailed_metric_route_keys
    content {
      id = "r${metric_query.key}"
      metric {
        namespace   = "AWS/ApiGateway"
        metric_name = "4xx"
        period      = 300
        stat        = "Sum"
        dimensions = {
          ApiId    = var.api_id
          Stage    = "$default"
          Method   = split(" ", metric_query.value)[0]
          Resource = split(" ", metric_query.value)[1]
        }
      }
    }
  }

  tags = {
    Environment = var.environment
  }
}

# p99 over 5 minutes: cold starts of the container-image Lambdas are a few
# seconds, so the threshold sits above them and two of three periods must
# breach - a release that doubled every response time, not a single cold
# start. At low traffic p99 is simply the slowest request, and some routes
# are slow by design (help-assistant, up to 28 s), so a period only counts
# with api_min_slow_requests requests above the threshold.
resource "aws_cloudwatch_metric_alarm" "api_p99_latency" {
  alarm_name          = "${local.prefix}api-p99-latency"
  alarm_description   = "p99 latency of the API (${var.api_name}) above ${var.api_p99_latency_threshold_ms} ms, with at least ${var.api_min_slow_requests} requests that slow per 5 minutes, for 10 of the last 15 minutes. Slow Lambda, a throttled table, or an external call (Stripe, SES) hanging - check the Lambda durations. See docs/RELEASES.md."
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.api_p99_latency_threshold_ms
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "gated"
    expression  = "IF(slow >= ${var.api_min_slow_requests}, p99, 0)"
    label       = "p99 latency (ms)"
    return_data = true
  }

  metric_query {
    id = "p99"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "Latency"
      period      = 300
      stat        = "p99"
      dimensions  = { ApiId = var.api_id }
    }
  }

  # TC(x:) = how many requests took longer than x ms.
  metric_query {
    id = "slow"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "Latency"
      period      = 300
      stat        = "TC(${var.api_p99_latency_threshold_ms}:)"
      dimensions  = { ApiId = var.api_id }
    }
  }

  tags = {
    Environment = var.environment
  }
}

# ---------- CloudFront (us-east-1) ----------

# Twin of the main topic for alarms that must live in us-east-1. Same
# addresses - each gets one more confirmation email from AWS after the
# first apply.
resource "aws_sns_topic" "alerts_us_east_1" {
  provider = aws.us_east_1
  name     = "${local.prefix}platform-alerts-us-east-1"

  tags = {
    Environment = var.environment
  }
}

resource "aws_sns_topic_policy" "alerts_us_east_1" {
  provider = aws.us_east_1
  arn      = aws_sns_topic.alerts_us_east_1.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowAccountPrincipals"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = ["sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes"]
        Resource  = aws_sns_topic.alerts_us_east_1.arn
      },
      {
        Sid       = "AllowCloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.alerts_us_east_1.arn
        Condition = {
          ArnLike = { "aws:SourceArn" = "arn:aws:cloudwatch:us-east-1:${data.aws_caller_identity.current.account_id}:alarm:*" }
        }
      }
    ]
  })
}

resource "aws_sns_topic_subscription" "email_us_east_1" {
  provider = aws.us_east_1
  for_each = toset(var.alert_emails)

  topic_arn = aws_sns_topic.alerts_us_east_1.arn
  protocol  = "email"
  endpoint  = each.value
}

# 5xxErrorRate is one of CloudFront's default (free) metrics. A 5xx from
# CloudFront means the origin itself failed: S3, or the API behind the admin
# app's /api proxy. Missing files (an emptied bucket, no index.html) answer
# 403/404 instead: the uptime checks and the deploy smoke test catch those,
# not a 4xx alarm, which scanners would fire. The rate only counts once the
# distribution saw var.cloudfront_min_requests requests in the period.
resource "aws_cloudwatch_metric_alarm" "cloudfront_5xx_rate" {
  provider = aws.us_east_1
  for_each = var.cloudfront_distributions

  alarm_name          = "${local.prefix}cloudfront-${each.key}-5xx-rate"
  alarm_description   = "More than ${var.cloudfront_5xx_threshold_percent}% of requests to the ${each.key} distribution (${each.value}) got a 5xx for 10 minutes. The origin itself is failing: S3, or the API behind the admin app. Check the API alarms and AWS Health; after a release, redeploy the previous commit (docs/RELEASES.md)."
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.cloudfront_5xx_threshold_percent
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts_us_east_1.arn]

  metric_query {
    id          = "gated"
    expression  = "IF(requests >= ${var.cloudfront_min_requests}, rate, 0)"
    label       = "5xx rate (%)"
    return_data = true
  }

  metric_query {
    id = "rate"
    metric {
      namespace   = "AWS/CloudFront"
      metric_name = "5xxErrorRate"
      period      = 300
      stat        = "Average"
      dimensions = {
        DistributionId = each.value
        Region         = "Global"
      }
    }
  }

  metric_query {
    id = "requests"
    metric {
      namespace   = "AWS/CloudFront"
      metric_name = "Requests"
      period      = 300
      stat        = "Sum"
      dimensions = {
        DistributionId = each.value
        Region         = "Global"
      }
    }
  }

  tags = {
    Environment = var.environment
  }
}
