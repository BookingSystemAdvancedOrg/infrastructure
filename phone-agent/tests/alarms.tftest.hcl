# Which failures mail the owner. Mocked AWS, plan only:
#   terraform -chdir=phone-agent init -backend=false && terraform -chdir=phone-agent test
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

variables {
  environment = "dev"
  region      = "eu-north-1"
  ecr_repository_urls = {
    "phone-agent"           = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent"
    "phone-agent-call"      = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-call"
    "phone-agent-jobs"      = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-jobs"
    "phone-agent-translate" = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-translate"
  }
  tenant_table_name      = "dev-tenant"
  tenant_table_arn       = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-tenant"
  location_table_name    = "dev-location"
  location_table_arn     = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-location"
  location_id_index_name = "byLocationId"
  user_table_name        = "dev-user"
  user_table_arn         = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-user"
  user_tenant_index_name = "byTenant"
  tool_function_arns = {
    "tenant-site-config"         = "arn:aws:lambda:eu-north-1:123456789012:function:dev-tenant-site-config:live"
    "get-availability"           = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-availability:live"
    "create-pending-reservation" = "arn:aws:lambda:eu-north-1:123456789012:function:dev-create-pending-reservation:live"
    "get-reservation"            = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-reservation:live"
    "mark-arrived"               = "arn:aws:lambda:eu-north-1:123456789012:function:dev-mark-arrived:live"
    "get-menu"                   = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-menu:live"
    "list-layout-version"        = "arn:aws:lambda:eu-north-1:123456789012:function:dev-list-layout-version:live"
  }
  notification_function_arn = "arn:aws:lambda:eu-north-1:123456789012:function:dev-notification:live"
  event_bus_name            = "dev-booqy-events"
  event_bus_arn             = "arn:aws:events:eu-north-1:123456789012:event-bus/dev-booqy-events"
  alert_topic_arn           = "arn:aws:sns:eu-north-1:123456789012:dev-alerts"
  voice_client              = "simulator"
  telephony_client          = "simulator"
  agent_model_client        = "simulator"
  phone_agent_model_id      = ""
}

run "async_jobs_alarm_on_their_dlq_only" {
  command = plan

  assert {
    condition     = toset(keys(aws_cloudwatch_metric_alarm.errors)) == toset(["phone-agent", "phone-agent-call"])
    error_message = "The retried async functions must not alarm on a first failed attempt"
  }

  assert {
    condition = (aws_cloudwatch_metric_alarm.jobs_dlq.alarm_name == "dev-phone-agent-jobs-dlq"
    && aws_lambda_function_event_invoke_config.jobs.maximum_retry_attempts == 2)
    error_message = "A job that fails every retry must reach the alarmed queue"
  }

  assert {
    condition     = aws_sqs_queue.jobs_dlq.message_retention_seconds == 21600
    error_message = "An old failure must expire, or the alarm never mails again"
  }
}

run "latency_and_provider_error_thresholds" {
  command = plan

  assert {
    condition = (aws_cloudwatch_metric_alarm.turn_latency["turn"].threshold == 2500
    && aws_cloudwatch_metric_alarm.turn_latency["tool_turn"].threshold == 3000)
    error_message = "Tool turns have their own latency budget"
  }

  assert {
    condition = (aws_cloudwatch_metric_alarm.provider_errors_hour.period == 3600
    && aws_cloudwatch_metric_alarm.provider_errors_hour.threshold == 3)
    error_message = "Errors at low call volume must alarm"
  }

  assert {
    condition = (aws_cloudwatch_metric_alarm.turn_cut.metric_name == "TurnCut"
      && aws_cloudwatch_metric_alarm.turn_cut.period == 3600
    && aws_cloudwatch_metric_alarm.turn_cut.threshold == 5)
    error_message = "A hanging model or tool must alarm at low call volume"
  }
}
