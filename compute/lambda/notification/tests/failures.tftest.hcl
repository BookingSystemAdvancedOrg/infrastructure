# A failed direct notice is kept and alarmed, never retried or replayed.
# Mocked AWS, nothing created:
#   terraform -chdir=compute/lambda/notification init -backend=false && terraform -chdir=compute/lambda/notification test

mock_provider "aws" {
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:eu-north-1:123456789012:dev-notification-failed-notices-dlq" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { version = "1" }
  }
}

variables {
  environment                          = "dev"
  role_arn                             = "arn:aws:iam::123456789012:role/dev-notification-role"
  role_name                            = "dev-notification-role"
  alert_topic_arn                      = "arn:aws:sns:eu-north-1:123456789012:dev-platform-alerts"
  ecr_repository_url                   = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-notification"
  no_reply_email_address               = "noreply@example.se"
  admin_dashboard_url                  = "https://admin.example.se"
  customer_site_url                    = "https://www.example.se"
  catering_link_signing_key_secret_arn = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:a"
  reservation_link_key_secret_arn      = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:b"
  tenant_table_name                    = "dev-tenant"
  location_table_name                  = "dev-location"
  location_id_index_name               = "byLocationId"
  reservation_table_name               = "dev-reservation"
  order_table_name                     = "dev-order"
  catering_requests_table_name         = "dev-catering-requests"
  finance_table_name                   = "dev-finance"
  request_guard_table_name             = "dev-request-guard"
  short_link_base                      = "https://admin.example.se/api/k"
}

run "a_failed_notice_is_kept" {
  assert {
    condition     = aws_lambda_function_event_invoke_config.live.destination_config[0].on_failure[0].destination == aws_sqs_queue.failed_notices.arn
    error_message = "A failed async notice must go to the failed-notices queue"
  }

  assert {
    condition     = aws_lambda_function_event_invoke_config.live.maximum_retry_attempts == 0
    error_message = "Notices are never retried: a retry can send the same message twice"
  }

  assert {
    condition     = aws_sqs_queue.failed_notices.sqs_managed_sse_enabled
    error_message = "The queue holds gift card codes and addresses: it must be encrypted"
  }
}

run "the_role_may_only_send_to_that_queue" {
  assert {
    condition = jsondecode(aws_iam_role_policy.failed_notices.policy).Statement == [{
      Sid      = "KeepFailedNotices"
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.failed_notices.arn
    }]
    error_message = "Only sqs:SendMessage on the failed-notices queue"
  }
}

run "one_failure_emails_the_operators" {
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.errors.threshold == 1
      && aws_cloudwatch_metric_alarm.errors.metric_name == "Errors"
      && aws_cloudwatch_metric_alarm.errors.dimensions["FunctionName"] == "dev-notification"
      && contains(aws_cloudwatch_metric_alarm.errors.alarm_actions, var.alert_topic_arn)
    )
    error_message = "One notification error must alarm"
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.failed_notices.threshold == 1
      && aws_cloudwatch_metric_alarm.failed_notices.metric_name == "ApproximateNumberOfMessagesVisible"
      && aws_cloudwatch_metric_alarm.failed_notices.dimensions["QueueName"] == aws_sqs_queue.failed_notices.name
      && contains(aws_cloudwatch_metric_alarm.failed_notices.alarm_actions, var.alert_topic_arn)
    )
    error_message = "One message in the failed-notices queue must alarm"
  }
}

run "late_messages_alarm" {
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.iterator_age.namespace == "AWS/Lambda"
      && aws_cloudwatch_metric_alarm.iterator_age.metric_name == "IteratorAge"
      && aws_cloudwatch_metric_alarm.iterator_age.dimensions["FunctionName"] == "dev-notification"
      && aws_cloudwatch_metric_alarm.iterator_age.statistic == "Maximum"
      && aws_cloudwatch_metric_alarm.iterator_age.period == 60
      && aws_cloudwatch_metric_alarm.iterator_age.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.iterator_age.comparison_operator == "GreaterThanThreshold"
      && aws_cloudwatch_metric_alarm.iterator_age.treat_missing_data == "notBreaching"
    )
    error_message = "Three minutes in a row behind the stream must alarm, and an idle stream must not"
  }

  # IteratorAge is in milliseconds.
  assert {
    condition     = aws_cloudwatch_metric_alarm.iterator_age.threshold == 2 * 60 * 1000
    error_message = "Messages more than 2 minutes late must alarm"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.iterator_age.alarm_actions == toset([var.alert_topic_arn]) && aws_cloudwatch_metric_alarm.iterator_age.ok_actions == null
    error_message = "The alarm emails the operators, and not when it is over"
  }
}
