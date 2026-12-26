# When the platform alarms email, and when not. Mocked AWS, nothing created:
#   terraform -chdir=monitoring/alerts init -backend=false && terraform -chdir=monitoring/alerts test

mock_provider "aws" {}

mock_provider "aws" {
  alias = "us_east_1"
}

variables {
  environment                 = "dev"
  region                      = "eu-north-1"
  alert_emails                = []
  dlq_queue_names             = {}
  replay_function_name        = "dev-dlq-replay"
  replay_interval_minutes     = 15
  sms_monthly_spend_limit_usd = 50
  lambda_concurrency_quota    = 1000
  api_id                      = "api1"
  api_name                    = "dev-api"
  api_endpoint                = "https://api.example.se"
  customer_site_url           = "https://anar.example.se"
  shared_site_url             = "https://public.example.se"
  admin_app_url               = "https://admin.example.se"
  smoke_test_host             = "anar.example.se"
  api_access_log_group_name   = "/aws/apigateway/dev-api"
  finance_task_log_group_name = "/aws/lambda/dev-platform-tenants"
  critical_route_keys         = ["POST /order", "GET /locations/{locationId}/orders"]
  detailed_metric_route_keys  = ["POST /auth/login", "POST /order"]
}

run "a_flood_of_refused_requests_alarms" {
  command = plan

  assert {
    condition = (
      toset([for q in aws_cloudwatch_metric_alarm.api_4xx.metric_query : "${q.metric[0].metric_name} ${q.metric[0].dimensions.Method} ${q.metric[0].dimensions.Resource}" if q.return_data != true]) == toset(["4xx POST /auth/login", "4xx POST /order"])
      && one([for q in aws_cloudwatch_metric_alarm.api_4xx.metric_query : q.expression if q.return_data == true]) == "SUM(METRICS())"
      && aws_cloudwatch_metric_alarm.api_4xx.threshold == 1500
    )
    error_message = "The 4xx of every route with its own metrics must count"
  }
}

run "a_failing_booking_or_order_route_alarms" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.critical_route_5xx.pattern == "{ ($.status = \"5*\") && (($.routeKey = \"POST /order\") || ($.routeKey = \"GET /locations/{locationId}/orders\")) }"
      && aws_cloudwatch_log_metric_filter.critical_route_5xx.log_group_name == "/aws/apigateway/dev-api"
    )
    error_message = "Every critical route's 5xx must be counted from the access log"
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.critical_route_5xx.metric_name == aws_cloudwatch_log_metric_filter.critical_route_5xx.metric_transformation[0].name
      && aws_cloudwatch_metric_alarm.critical_route_5xx.threshold == 2
      && aws_cloudwatch_metric_alarm.critical_route_5xx.period == 300
      && aws_cloudwatch_metric_alarm.critical_route_5xx.datapoints_to_alarm == 2
      && aws_cloudwatch_metric_alarm.critical_route_5xx.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.critical_route_5xx.treat_missing_data == "notBreaching"
    )
    error_message = "Two 5xx per 5 minutes in 2 of 3 periods must mail"
  }
}

run "a_few_slow_requests_do_not_alarm" {
  command = plan

  assert {
    condition = (
      one([for q in aws_cloudwatch_metric_alarm.api_p99_latency.metric_query : q.expression if q.return_data == true]) == "IF(slow >= 5, p99, 0)"
      && { for q in aws_cloudwatch_metric_alarm.api_p99_latency.metric_query : q.id => q.metric[0].stat if q.id != "gated" } == { p99 = "p99", slow = "TC(5000:)" }
    )
    error_message = "p99 latency must only count with 5 requests above the threshold"
  }
}

run "sms_spend_mails_once_a_month" {
  command = plan

  assert {
    condition     = aws_cloudwatch_metric_alarm.sms_spend[0].treat_missing_data == "ignore" && aws_cloudwatch_metric_alarm.sms_spend_half[0].treat_missing_data == "ignore"
    error_message = "An hour without SMS must not reset the spend alarms"
  }
}

run "the_replay_must_keep_failing" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.replay_errors.period == 900
      && aws_cloudwatch_metric_alarm.replay_errors.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.replay_errors.datapoints_to_alarm == 2
    )
    error_message = "Two of three replay intervals must fail before it mails"
  }

  assert {
    condition = (
      aws_cloudwatch_log_metric_filter.replay_escalation_failed.log_group_name == "/aws/lambda/dev-dlq-replay"
      && aws_cloudwatch_log_metric_filter.replay_escalation_failed.pattern == "escalation_failed"
      && aws_cloudwatch_log_metric_filter.replay_escalation_failed.metric_transformation[0].name == aws_cloudwatch_metric_alarm.replay_escalation_failed.metric_name
      && aws_cloudwatch_metric_alarm.replay_escalation_failed.threshold == 1
    )
    error_message = "One give-up mail that could not be sent must alarm"
  }
}

run "a_job_that_stops_running_alarms" {
  command = plan

  variables {
    scheduled_jobs = {
      marketing-send = { function_name = "dev-marketing-send", silent_after = { period = 300, evaluation = 3 } }
      tenant-purge   = { function_name = "dev-tenant-purge", silent_after = { period = 3600, evaluation = 27 } }
      not-scheduled  = { function_name = "dev-not-scheduled", silent_after = null }
    }
  }

  assert {
    condition = { for k, a in aws_cloudwatch_metric_alarm.job_silent : k => [a.dimensions.FunctionName, a.period, a.evaluation_periods] } == {
      dlq-replay     = ["dev-dlq-replay", 900, 3]
      marketing-send = ["dev-marketing-send", 300, 3]
      tenant-purge   = ["dev-tenant-purge", 3600, 27]
      uptime-check   = ["dev-uptime-check", 300, 3]
    }
    error_message = "Every scheduled job needs its own silence alarm, and a job without a schedule none"
  }

  assert {
    condition = alltrue([
      for a in aws_cloudwatch_metric_alarm.job_silent :
      a.treat_missing_data == "breaching" && a.metric_name == "Invocations" && a.statistic == "Sum" && a.threshold == 1 && a.comparison_operator == "LessThanThreshold"
    ])
    error_message = "No invocations sends no data: missing data must alarm"
  }
}

run "no_uptime_schedule_no_silence_alarm" {
  command = plan

  variables {
    uptime_check_enabled = false
  }

  assert {
    condition     = keys(aws_cloudwatch_metric_alarm.job_silent) == ["dlq-replay"]
    error_message = "A schedule that is off must not alarm"
  }
}

run "the_public_site_has_its_own_check" {
  command = plan

  assert {
    condition     = output.uptime_checks["shared-site"].url == "https://public.example.se" && contains(keys(aws_cloudwatch_metric_alarm.uptime), "shared-site")
    error_message = "With a test restaurant's host, the public distribution needs its own check"
  }
}

run "no_test_restaurant_no_double_check" {
  command = plan

  variables {
    customer_site_url = "https://public.example.se"
    smoke_test_host   = ""
  }

  assert {
    condition     = toset(keys(output.uptime_checks)) == toset(["customer-site", "admin-app", "site-config"])
    error_message = "customer-site already loads the public distribution"
  }
}

run "the_concurrency_alarm_follows_the_quota" {
  command = plan

  variables {
    lambda_concurrency_quota = 2000
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.lambda_concurrency.threshold == 1400
      && aws_cloudwatch_metric_alarm.lambda_concurrency.metric_name == "ClaimedAccountConcurrency"
      && aws_cloudwatch_metric_alarm.lambda_concurrency.dimensions == null
      && aws_cloudwatch_metric_alarm.lambda_concurrency.datapoints_to_alarm == 3
      && aws_cloudwatch_metric_alarm.lambda_concurrency.evaluation_periods == 5
    )
    error_message = "The alarm must fire at 70% of the account's quota"
  }
}

run "a_finance_run_that_never_finishes_alarms" {
  command = plan

  assert {
    condition = { for k, f in aws_cloudwatch_log_metric_filter.finance_task_done : k => "${f.log_group_name} ${f.pattern}" } == {
      invoice = "/aws/lambda/dev-platform-tenants \"financeTask\" \"invoice\" \"done\""
      dunning = "/aws/lambda/dev-platform-tenants \"financeTask\" \"dunning\" \"done\""
    }
    error_message = "Each finished run must be counted from the function's log"
  }

  assert {
    condition = alltrue([
      for k, a in aws_cloudwatch_metric_alarm.finance_task_silent :
      a.metric_name == aws_cloudwatch_log_metric_filter.finance_task_done[k].metric_transformation[0].name
      && a.threshold == 1 && a.comparison_operator == "LessThanThreshold"
      && a.period == 3600 && a.evaluation_periods == 27
      && a.treat_missing_data == "breaching"
    ]) && length(aws_cloudwatch_metric_alarm.finance_task_silent) == 2
    error_message = "No finished invoice or dunning run in 27 hours must mail"
  }
}
