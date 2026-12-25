# Status-change and timer handler for the catering workflow. The schedules it
# creates target THIS function: the handler takes its own ARN from
# context.invoked_function_arn (it can't be passed in here - a function's
# environment can't reference its own ARN).
#
# Schedule names are deterministic (<action>-<requestId>), so a retried
# stream record re-creates the same schedule instead of a duplicate, and
# every schedule is created with ActionAfterCompletion = DELETE and
# DeadLetterConfig = SCHEDULER_DLQ_ARN.

locals {
  function_name = var.environment == "prod" ? "catering-lifecycle" : "${var.environment}-catering-lifecycle"
}

# Declared explicitly, not left to be auto-created on first invoke, so log
# retention is actually controlled instead of defaulting to "never expire".
resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 30

  tags = {
    Environment = var.environment
  }
}

resource "aws_lambda_function" "this" {
  # Every code/config change Terraform makes is published as a new version.
  # Callers never invoke the function directly - they invoke the "live"
  # alias (alias.tf).
  publish = true

  function_name = local.function_name
  role          = var.role_arn
  package_type  = "Image"
  image_uri     = "${var.ecr_repository_url}:latest"
  # Terraform only sets the first image. The app pipelines own the code and
  # release <repo>:<sha>; without this every apply after an app release
  # resets image_uri to :latest, publishes a new version of every function
  # and the release step has to roll all of them out again.
  lifecycle {
    ignore_changes = [image_uri]
  }
  architectures = ["arm64"]

  timeout     = 60
  memory_size = 512

  environment {
    variables = {
      TENANT_TABLE_NAME                   = var.tenant_table_name
      LOCATION_ID_INDEX_NAME              = var.location_id_index_name
      ENVIRONMENT                         = var.environment
      CATERING_REQUESTS_TABLE_NAME        = var.catering_requests_table_name
      CATERING_REQUEST_HISTORY_TABLE_NAME = var.catering_request_history_table_name
      LOCATION_TABLE_NAME                 = var.location_table_name
      STRIPE_SECRET_ARN                   = var.stripe_secret_arn
      SIGNING_PROVIDER_SECRET_ARN         = var.signing_provider_secret_arn
      STRIPE_API_VERSION                  = var.stripe_api_version
      SCHEDULE_GROUP_NAME                 = var.schedule_group_name
      SCHEDULER_INVOKE_ROLE_ARN           = var.scheduler_invoke_role_arn
      SCHEDULER_DLQ_ARN                   = var.scheduler_dlq_arn
    }
  }

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_group.this]
}

# EventBridge Scheduler invokes this function ASYNCHRONOUSLY, so a failing
# run is handled by Lambda's async retry logic, not by Scheduler: after the
# retries below, Lambda hands the invocation record (original input in
# requestPayload) to the scheduled-invocation DLQ. Configured here, so no
# application code has to set anything per schedule. dlq-replay redelivers
# from that queue on its own schedule.
resource "aws_lambda_function_event_invoke_config" "this" {
  function_name                = aws_lambda_function.this.function_name
  maximum_retry_attempts       = 2
  maximum_event_age_in_seconds = 21600 # 6h - a timer older than that is stale

  destination_config {
    on_failure {
      destination = var.failure_destination_arn
    }
  }
}

# Same retry/DLQ settings for invocations through the "live" alias - an
# event invoke config only applies to the qualifier it is attached to.
# The unqualified one above stays for schedules created before the alias.
resource "aws_lambda_function_event_invoke_config" "live" {
  function_name                = aws_lambda_function.this.function_name
  qualifier                    = aws_lambda_alias.live.name
  maximum_retry_attempts       = 2
  maximum_event_age_in_seconds = 21600 # 6h - a timer older than that is stale

  destination_config {
    on_failure {
      destination = var.failure_destination_arn
    }
  }
}

# Late here means late timers and invoices, which nobody else would notice.
resource "aws_cloudwatch_metric_alarm" "iterator_age" {
  alarm_name          = "${local.function_name}-iterator-age"
  alarm_description   = "catering-lifecycle is more than 10 minutes behind the catering-requests stream: reminders and deadlines are not scheduled and company invoices are not issued. Booqy: look in its logs for failing records; if there are none, GetRecords is being throttled because too many functions read the same stream."
  namespace           = "AWS/Lambda"
  metric_name         = "IteratorAge"
  dimensions          = { FunctionName = aws_lambda_function.this.function_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 600000 # milliseconds
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}
