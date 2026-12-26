locals {
  function_name = var.environment == "prod" ? "mark-arrived" : "${var.environment}-mark-arrived"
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

  timeout     = 28
  memory_size = 512

  environment {
    variables = merge({
      TENANT_TABLE_NAME                    = var.tenant_table_name
      LOCATION_TABLE_NAME                  = var.location_table_name
      STRIPE_SECRET_ARN                    = var.stripe_secret_arn # card-guarantee fees and refunds
      STRIPE_API_VERSION                   = var.stripe_api_version
      LOCATION_ID_INDEX_NAME               = var.location_id_index_name
      ENVIRONMENT                          = var.environment
      RESERVATION_TABLE_NAME               = var.reservation_table_name
      SLOT_OCCUPANCY_TABLE_NAME            = var.slot_occupancy_table_name
      PUBLISHED_LAYOUT_SNAPSHOT_TABLE_NAME = var.published_layout_snapshot_table_name
      USER_TABLE_NAME                      = var.user_table_name
      # The card link SMS of a booking that grew past the card threshold.
      NOTIFICATION_FUNCTION_NAME = var.notification_function_arn
      SHORT_LINK_BASE            = var.short_link_base
      # Whether an SMS to the guest could be sent this month (read only).
      FINANCE_TABLE_NAME           = var.finance_table_name
      SMS_PLATFORM_PARTS_PER_MONTH = var.sms_parts_per_month
    }, var.privacy_env) # booking retention (root privacy-consent.tf)
  }

  tags = {
    Environment = var.environment
  }
}
