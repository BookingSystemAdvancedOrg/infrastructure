# Owner-facing account API (/tenant - tenant pool JWT; the handler only ever
# touches the tenant in the caller's tenant_id claim and requires role
# owner_user for writes and Stripe links).

locals {
  function_name = var.environment == "prod" ? "tenant-account" : "${var.environment}-tenant-account"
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
    variables = {
      LOCATION_ID_INDEX_NAME = var.location_id_index_name
      ENVIRONMENT            = var.environment
      TENANT_TABLE_NAME      = var.tenant_table_name
      LOCATION_TABLE_NAME    = var.location_table_name
      USER_TABLE_NAME        = var.user_table_name
      FINANCE_TABLE_NAME     = var.finance_table_name # this month's SMS used/limit on GET /tenant
      STRIPE_SECRET_ARN      = var.stripe_secret_arn
      STRIPE_API_VERSION     = var.stripe_api_version
      ADMIN_APP_URL          = var.admin_app_url
      # What Booqy Admin tells the owner about the payment terms (the same
      # values platform-tenants invoices with).
      BILLING_DAYS_UNTIL_DUE         = tostring(var.billing_days_until_due)
      BILLING_DAYS_UNTIL_DUE_NO_CARD = tostring(var.billing_days_until_due_no_card)
    }
  }

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_group.this]
}
