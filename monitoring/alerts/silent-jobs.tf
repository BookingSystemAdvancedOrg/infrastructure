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
