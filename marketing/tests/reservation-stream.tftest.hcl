# A cancelled or missed booking must reach marketing-sync, which takes its
# held visit date back. Offline, plan only, as failed-events.tftest.hcl:
#   terraform -chdir=marketing init -backend=false && terraform -chdir=marketing test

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

override_resource {
  target          = aws_sqs_queue.sync_dropped_records
  override_during = plan
  values          = { arn = "arn:aws:sqs:eu-north-1:123456789012:dev-marketing-sync-dropped-records-dlq" }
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

run "cancelled_and_missed_bookings_reach_marketing_sync" {
  command = plan

  plan_options {
    target = [aws_lambda_event_source_mapping.reservations]
  }

  assert {
    condition = toset(jsondecode(one(aws_lambda_event_source_mapping.reservations.filter_criteria[0].filter).pattern).dynamodb.NewImage.status.S) == toset([
      "reserved", "arrived",
      "cancelled_no_charge", "cancelled_by_restaurant", "cancelled_charged", "cancelled_charge_failed",
      "no_show", "no_show_charged", "no_show_charge_failed",
    ])
    error_message = "marketing-sync must see reserved, arrived, cancelled and no-show bookings"
  }
}

run "a_dropped_record_is_kept_and_alarmed" {
  command = plan

  plan_options {
    target = [
      aws_lambda_event_source_mapping.reservations,
      aws_lambda_event_source_mapping.orders,
      aws_cloudwatch_metric_alarm.sync_dropped_records,
    ]
  }

  assert {
    condition = alltrue([
      for mapping in [aws_lambda_event_source_mapping.reservations, aws_lambda_event_source_mapping.orders] :
      mapping.destination_config[0].on_failure[0].destination_arn == aws_sqs_queue.sync_dropped_records.arn
    ])
    error_message = "A booking or order marketing-sync gave up on must go to the dropped-records queue"
  }

  assert {
    condition = jsondecode(aws_iam_role_policy.sync_dropped_records.policy).Statement == [{
      Sid      = "KeepDroppedStreamRecords"
      Effect   = "Allow"
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.sync_dropped_records.arn
    }]
    error_message = "Only sqs:SendMessage on the dropped-records queue"
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync_dropped_records.threshold == 1
      && aws_cloudwatch_metric_alarm.sync_dropped_records.dimensions["QueueName"] == aws_sqs_queue.sync_dropped_records.name
      && contains(aws_cloudwatch_metric_alarm.sync_dropped_records.alarm_actions, var.alert_topic_arn)
    )
    error_message = "One dropped record must alarm"
  }
}

run "late_statistics_alarm" {
  command = plan

  plan_options {
    target = [aws_cloudwatch_metric_alarm.sync_iterator_age]
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync_iterator_age.namespace == "AWS/Lambda"
      && aws_cloudwatch_metric_alarm.sync_iterator_age.metric_name == "IteratorAge"
      && aws_cloudwatch_metric_alarm.sync_iterator_age.dimensions["FunctionName"] == "dev-marketing-sync"
      && aws_cloudwatch_metric_alarm.sync_iterator_age.statistic == "Maximum"
      && aws_cloudwatch_metric_alarm.sync_iterator_age.period == 60
      && aws_cloudwatch_metric_alarm.sync_iterator_age.evaluation_periods == 3
      && aws_cloudwatch_metric_alarm.sync_iterator_age.comparison_operator == "GreaterThanThreshold"
      && aws_cloudwatch_metric_alarm.sync_iterator_age.treat_missing_data == "notBreaching"
    )
    error_message = "Three minutes in a row behind the stream must alarm, and an idle stream must not"
  }

  # IteratorAge is in milliseconds.
  assert {
    condition     = aws_cloudwatch_metric_alarm.sync_iterator_age.threshold == 60 * 60 * 1000
    error_message = "Marketing figures more than an hour late must alarm"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.sync_iterator_age.alarm_actions == toset([var.alert_topic_arn]) && aws_cloudwatch_metric_alarm.sync_iterator_age.ok_actions == null
    error_message = "The alarm emails the operators, and not when it is over"
  }
}
