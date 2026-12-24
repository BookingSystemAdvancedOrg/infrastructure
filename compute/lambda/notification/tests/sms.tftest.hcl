# What the function needs to send SMS cheaply and within the account's limit.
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

run "short_links" {
  assert {
    condition     = aws_lambda_function.this.environment[0].variables["SHORT_LINK_BASE"] == "https://admin.example.se/api/k"
    error_message = "Without SHORT_LINK_BASE every booking SMS carries the long link and costs more"
  }
}
