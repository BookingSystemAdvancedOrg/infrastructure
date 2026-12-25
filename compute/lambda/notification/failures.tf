# Direct notices (gift card codes, tickets, waitlist offers, ...) that failed.
# The caller has already recorded them as sent, so without this they are lost
# with nobody told.
#
# Deliberately NOT replayed: dlq-replay does not know this queue. A timeout can
# come after SES took the email (a replay sends it twice), a late waitlist offer
# is stale, and dlq-replay emails the body of a message it gives up on. The
# bodies here hold gift card codes and guests' addresses: they stay in the
# encrypted queue, and the alarm emails below carry only the fixed text.

resource "aws_sqs_queue" "failed_notices" {
  name                      = "${local.function_name}-failed-notices-dlq"
  message_retention_seconds = 1209600 # 14 days
  sqs_managed_sse_enabled   = true

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy" "failed_notices" {
  name = "failed-notices-dlq-send"
  role = var.role_name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "KeepFailedNotices"
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.failed_notices.arn
    }]
  })
}

resource "aws_cloudwatch_metric_alarm" "failed_notices" {
  alarm_name          = "${aws_sqs_queue.failed_notices.name}-not-empty"
  alarm_description   = "An email or SMS (gift card code, ticket, waitlist offer) failed and is not retried. Look in the queue ${aws_sqs_queue.failed_notices.name} and the notification logs, reach the guest another way (gift card: send a new code from the admin app), then delete the message. Never copy the message anywhere: it can hold a gift card code and guest details."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.failed_notices.name }
  statistic           = "Maximum"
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

# The live error-rate alarm needs 3 errors in a minute; one failed notice is
# one guest without their code. Also fires while the queue above is already
# in alarm, so a second failure is not silent. Two periods: Lambda timestamps
# an error at the start of the invocation, a timeout lands up to 28 s back.
resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name          = "${local.function_name}-errors"
  alarm_description   = "The notification Lambda failed (an exception, a timeout or out of memory): an email or SMS to a guest or restaurant may not have been sent. Check its logs and the queue ${aws_sqs_queue.failed_notices.name}."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.this.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 2
  datapoints_to_alarm = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

# Three streams, one alarm: Lambda reports IteratorAge per function, not per
# stream.
resource "aws_cloudwatch_metric_alarm" "iterator_age" {
  alarm_name          = "${local.function_name}-iterator-age"
  alarm_description   = "notification is more than 2 minutes behind a stream it reads (reservation, order or catering-requests): booking, order and catering messages reach guests late. Booqy: look in its logs for failing records; if there are none, GetRecords is being throttled because too many functions read the same stream."
  namespace           = "AWS/Lambda"
  metric_name         = "IteratorAge"
  dimensions          = { FunctionName = aws_lambda_function.this.function_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 120000 # milliseconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}
