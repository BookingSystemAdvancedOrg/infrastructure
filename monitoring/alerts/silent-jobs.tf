# Scheduled jobs that stop running. A dead schedule, a role that may no longer
# invoke or a broken live alias gives no error, only no invocations, so here
# missing data is the failure. FunctionName alone sums all versions and aliases.

locals {
  silent_jobs = merge(
    { for name, job in var.scheduled_jobs : name => job if job.silent_after != null },
    {
      dlq-replay = {
        function_name = var.replay_function_name
        silent_after  = { period = var.replay_interval_minutes * 60, evaluation = 3 }
      }
    },
    var.uptime_check_enabled ? {
      uptime-check = {
        function_name = local.uptime_function_name
        silent_after  = { period = 300, evaluation = 3 }
      }
    } : {},
  )
}

resource "aws_cloudwatch_metric_alarm" "job_silent" {
  for_each = local.silent_jobs

  alarm_name        = "${each.value.function_name}-silent"
  alarm_description = "${each.key} has not run for ${each.value.silent_after.period < 3600 ? "${each.value.silent_after.period * each.value.silent_after.evaluation / 60} minutes" : "${each.value.silent_after.period * each.value.silent_after.evaluation / 3600} hours"}: check the schedule, its role and the live alias."
  namespace         = "AWS/Lambda"
  metric_name       = "Invocations"
  dimensions        = { FunctionName = each.value.function_name }

  statistic           = "Sum"
  period              = each.value.silent_after.period
  evaluation_periods  = each.value.silent_after.evaluation
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = {
    Environment = var.environment
  }
}

# The daily finance tasks of platform-tenants. The function also serves the
# console's API calls, so invocations say nothing: each finished run is counted
# from its log line ({"financeTask": "invoice", "result": "done"}). Nothing
# counted in 27 hours emails. No default_value: no run means no data.
locals {
  finance_tasks = {
    invoice = "Restaurants are not invoiced."
    dunning = "No reminders, suspensions or Free plan changes happen."
  }
}

resource "aws_cloudwatch_log_metric_filter" "finance_task_done" {
  for_each = local.finance_tasks

  name           = "${local.prefix}finance-${each.key}-done"
  log_group_name = var.finance_task_log_group_name
  pattern        = "\"financeTask\" \"${each.key}\" \"done\""

  metric_transformation {
    name      = "FinanceTaskDone-${each.key}"
    namespace = "Booqy/${var.environment}"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "finance_task_silent" {
  for_each = local.finance_tasks

  alarm_name        = "${local.prefix}finance-${each.key}-silent"
  alarm_description = "The daily ${each.key} run has not finished for 27 hours. ${each.value} Check the schedule, its role, the live alias and the platform-tenants log; the next run catches up."
  namespace         = "Booqy/${var.environment}"
  metric_name       = aws_cloudwatch_log_metric_filter.finance_task_done[each.key].metric_transformation[0].name

  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 27
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"

  alarm_actions = [aws_sns_topic.alerts.arn]

  tags = {
    Environment = var.environment
  }
}
