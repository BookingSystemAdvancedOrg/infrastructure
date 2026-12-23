# An SES event marketing-sync cannot handle is kept and alarmed, not dropped.
# Offline provider, plan only (no AWS account, nothing created):
#   terraform -chdir=marketing init -backend=false && terraform -chdir=marketing test
# Targeted, and not a mock_provider: those refuse a module with an ephemeral
# resource (the link key).

provider "aws" {
  region                      = "eu-north-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
}

override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_resource {
  target          = aws_sqs_queue.sync_failed_events
  override_during = plan
  values          = { arn = "arn:aws:sqs:eu-north-1:123456789012:dev-marketing-sync-failed-events-dlq" }
}

variables {
  environment = "dev"
  region      = "eu-north-1"
  ecr_repository_urls = {
    "marketing"        = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-marketing"
    "marketing-public" = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-marketing-public"
    "marketing-send"   = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-marketing-send"
    "marketing-sync"   = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-marketing-sync"
  }
  tenant_table_name           = "dev-tenant"
  location_table_name         = "dev-location"
  location_id_index_name      = "byLocationId"
  user_table_name             = "dev-user"
  user_table_arn              = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-user"
  menu_table_name             = "dev-menu"
  menu_table_arn              = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-menu"
  menu_image_base_url         = "https://www.example.se"
  customer_site_url           = "https://www.example.se"
  admin_app_url               = "https://admin.example.se"
  reservation_table_name      = "dev-reservation"
  reservation_stream_arn      = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-reservation/stream/1"
  order_table_name            = "dev-order"
  order_stream_arn            = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-order/stream/1"
  ses_identity_arn            = "arn:aws:ses:eu-north-1:123456789012:identity/example.se"
  from_address                = "noreply@example.se"
  finance_table_name          = "dev-finance"
  finance_table_arn           = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-finance"
  request_guard_table_name    = "dev-request-guard"
  request_guard_table_arn     = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-request-guard"
  payment_intent_role_name    = "dev-payment-intent-role"
  catering_requests_role_name = "dev-catering-requests-role"
  bot_check_enforced          = false
  site_waf_secret             = "test"
  cloudfront_edge_secret      = "test"
  alert_topic_arn             = "arn:aws:sns:eu-north-1:123456789012:dev-platform-alerts"
}

run "a_failed_event_is_kept" {
  command = plan

  plan_options {
    target = [
      aws_lambda_function_event_invoke_config.sync,
      aws_cloudwatch_metric_alarm.sync_failed_events,
    ]
  }

  assert {
    condition     = aws_lambda_function_event_invoke_config.sync.destination_config[0].on_failure[0].destination == aws_sqs_queue.sync_failed_events.arn
    error_message = "An SES event marketing-sync gave up on must go to the failed-events queue"
  }

  assert {
    condition     = aws_lambda_function_event_invoke_config.sync.function_name == "dev-marketing-sync" && aws_lambda_function_event_invoke_config.sync.qualifier == "live"
    error_message = "The destination must be on the alias EventBridge invokes"
  }

  assert {
    condition     = aws_sqs_queue.sync_failed_events.sqs_managed_sse_enabled
    error_message = "The queue holds guests' addresses: it must be encrypted"
  }
}

run "the_role_may_only_send_to_that_queue" {
  command = plan

  plan_options {
    target = [
      aws_lambda_function_event_invoke_config.sync,
      aws_cloudwatch_metric_alarm.sync_failed_events,
    ]
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.sync_failed_events.policy).Statement == [{
      Sid      = "KeepFailedSesEvents"
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.sync_failed_events.arn
    }]
    error_message = "Only sqs:SendMessage on the failed-events queue"
  }
}

run "one_kept_event_emails_the_operators" {
  command = plan

  plan_options {
    target = [
      aws_lambda_function_event_invoke_config.sync,
      aws_cloudwatch_metric_alarm.sync_failed_events,
    ]
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync_failed_events.threshold == 1
      && aws_cloudwatch_metric_alarm.sync_failed_events.metric_name == "ApproximateNumberOfMessagesVisible"
      && aws_cloudwatch_metric_alarm.sync_failed_events.dimensions["QueueName"] == aws_sqs_queue.sync_failed_events.name
      && contains(aws_cloudwatch_metric_alarm.sync_failed_events.alarm_actions, var.alert_topic_arn)
    )
    error_message = "One message in the failed-events queue must alarm"
  }
}
