# Campaigns leave room in the shared SES quota for booking confirmations.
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
  target          = aws_secretsmanager_secret.link_key
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:dev-marketing/link-key" }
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

run "marketing_send_can_hold_back" {
  command = plan

  plan_options {
    target = [aws_lambda_function.fn, aws_iam_role_policy.fn]
  }

  assert {
    condition     = aws_lambda_function.fn["marketing-send"].environment[0].variables["MARKETING_SES_SHARE"] == "0.7"
    error_message = "marketing-send must stop at 70% of the account's SES quota"
  }

  assert {
    condition = [for s in local.statements["marketing-send"] : s if s.Sid == "ReadSesQuota"] == [{
      Sid      = "ReadSesQuota"
      Effect   = "Allow"
      Action   = ["ses:GetSendQuota"]
      Resource = "*"
    }]
    error_message = "marketing-send must be able to read the SES quota, and only read it"
  }

  assert {
    condition = alltrue([
      for name, statements in local.statements : !contains(statements[*].Sid, "ReadSesQuota") if name != "marketing-send"
    ])
    error_message = "Only marketing-send reads the SES quota"
  }
}
