# What the API logs, limits and measures. Mocked AWS, nothing created:
#   terraform -chdir=network/api-gateway init -backend=false && terraform -chdir=network/api-gateway test

mock_provider "aws" {}

variables {
  accounting_invoke_arn                    = "accounting-invoke-arn"
  accounting_function_name                 = "accounting-function-name"
  print_jobs_invoke_arn                    = "print-jobs-invoke-arn"
  print_jobs_function_name                 = "print-jobs-function-name"
  print_device_invoke_arn                  = "print-device-invoke-arn"
  print_device_function_name               = "print-device-function-name"
  guest_privacy_invoke_arn                 = "guest-privacy-invoke-arn"
  guest_privacy_function_name              = "guest-privacy-function-name"
  environment                              = "dev"
  region                                   = "eu-north-1"
  cognito_user_pool_id                     = "cognito-user-pool-id"
  cognito_client_id                        = "cognito-client-id"
  allowed_origins                          = ["*"]
  get_location_function_name               = "get-location-function-name"
  get_location_invoke_arn                  = "get-location-invoke-arn"
  create_location_function_name            = "create-location-function-name"
  create_location_invoke_arn               = "create-location-invoke-arn"
  get_menu_function_name                   = "get-menu-function-name"
  get_menu_invoke_arn                      = "get-menu-invoke-arn"
  manage_menu_function_name                = "manage-menu-function-name"
  manage_menu_invoke_arn                   = "manage-menu-invoke-arn"
  get_availability_function_name           = "get-availability-function-name"
  get_availability_invoke_arn              = "get-availability-invoke-arn"
  create_pending_reservation_function_name = "create-pending-reservation-function-name"
  create_pending_reservation_invoke_arn    = "create-pending-reservation-invoke-arn"
  get_reservation_function_name            = "get-reservation-function-name"
  get_reservation_invoke_arn               = "get-reservation-invoke-arn"
  get_order_function_name                  = "get-order-function-name"
  get_order_invoke_arn                     = "get-order-invoke-arn"
  payment_intent_function_name             = "payment-intent-function-name"
  payment_intent_invoke_arn                = "payment-intent-invoke-arn"
  cancel_reservation_function_name         = "cancel-reservation-function-name"
  cancel_reservation_invoke_arn            = "cancel-reservation-invoke-arn"
  mark_arrived_function_name               = "mark-arrived-function-name"
  mark_arrived_invoke_arn                  = "mark-arrived-invoke-arn"
  block_table_function_name                = "block-table-function-name"
  block_table_invoke_arn                   = "block-table-invoke-arn"
  manage_layout_element_function_name      = "manage-layout-element-function-name"
  manage_layout_element_invoke_arn         = "manage-layout-element-invoke-arn"
  publish_layout_function_name             = "publish-layout-function-name"
  publish_layout_invoke_arn                = "publish-layout-invoke-arn"
  list_layout_version_function_name        = "list-layout-version-function-name"
  list_layout_version_invoke_arn           = "list-layout-version-invoke-arn"
  activate_layout_version_function_name    = "activate-layout-version-function-name"
  activate_layout_version_invoke_arn       = "activate-layout-version-invoke-arn"
  manage_auth_function_name                = "manage-auth-function-name"
  manage_auth_invoke_arn                   = "manage-auth-invoke-arn"
  manage_user_function_name                = "manage-user-function-name"
  manage_user_invoke_arn                   = "manage-user-invoke-arn"
  pre_signed_url_function_name             = "pre-signed-url-function-name"
  pre_signed_url_invoke_arn                = "pre-signed-url-invoke-arn"
  manage_order_function_name               = "manage-order-function-name"
  manage_order_invoke_arn                  = "manage-order-invoke-arn"
  table_order_function_name                = "table-order-function-name"
  table_order_invoke_arn                   = "table-order-invoke-arn"
  catering_settings_function_name          = "catering-settings-function-name"
  catering_settings_invoke_arn             = "catering-settings-invoke-arn"
  catering_discount_tiers_function_name    = "catering-discount-tiers-function-name"
  catering_discount_tiers_invoke_arn       = "catering-discount-tiers-invoke-arn"
  catering_requests_function_name          = "catering-requests-function-name"
  catering_requests_invoke_arn             = "catering-requests-invoke-arn"
  catering_offer_function_name             = "catering-offer-function-name"
  catering_offer_invoke_arn                = "catering-offer-invoke-arn"
  catering_customer_function_name          = "catering-customer-function-name"
  catering_customer_invoke_arn             = "catering-customer-invoke-arn"
  catering_signing_webhook_function_name   = "catering-signing-webhook-function-name"
  catering_signing_webhook_invoke_arn      = "catering-signing-webhook-invoke-arn"
  platform_user_pool_id                    = "platform-user-pool-id"
  platform_client_id                       = "platform-client-id"
  platform_tenants_function_name           = "platform-tenants-function-name"
  platform_tenants_invoke_arn              = "platform-tenants-invoke-arn"
  tenant_account_function_name             = "tenant-account-function-name"
  tenant_account_invoke_arn                = "tenant-account-invoke-arn"
  insights_function_name                   = "insights-function-name"
  insights_invoke_arn                      = "insights-invoke-arn"
  tenant_site_config_function_name         = "tenant-site-config-function-name"
  tenant_site_config_invoke_arn            = "tenant-site-config-invoke-arn"
  marketing_function_name                  = "marketing-function-name"
  marketing_invoke_arn                     = "marketing-invoke-arn"
  marketing_public_function_name           = "marketing-public-function-name"
  marketing_public_invoke_arn              = "marketing-public-invoke-arn"
  feature_integrations = {
    "meta-ads"        = { function_name = "meta-ads", invoke_arn = "meta-ads-arn" }
    "site-builder"    = { function_name = "site-builder", invoke_arn = "site-builder-arn" }
    "guest-crm"       = { function_name = "guest-crm", invoke_arn = "guest-crm-arn" }
    "google-business" = { function_name = "google-business", invoke_arn = "google-business-arn" }
    "gift-cards"      = { function_name = "gift-cards", invoke_arn = "gift-cards-arn" }
    "waitlist"        = { function_name = "waitlist", invoke_arn = "waitlist-arn" }
    "site-translate"  = { function_name = "site-translate", invoke_arn = "site-translate-arn" }
    "social-posting"  = { function_name = "social-posting", invoke_arn = "social-posting-arn" }
    "personalliggare" = { function_name = "personalliggare", invoke_arn = "personalliggare-arn" }
    "accounting-sync" = { function_name = "accounting-sync", invoke_arn = "accounting-sync-arn" }
    "dish-margin"     = { function_name = "dish-margin", invoke_arn = "dish-margin-arn" }
    "events-tickets"  = { function_name = "events-tickets", invoke_arn = "events-tickets-arn" }
    "phone-agent"     = { function_name = "phone-agent", invoke_arn = "phone-agent-arn" }
    "help-assistant"  = { function_name = "help-assistant", invoke_arn = "help-assistant-arn" }
    "user-backdrop"   = { function_name = "user-backdrop", invoke_arn = "user-backdrop-arn" }
    "support-reports" = { function_name = "support-reports", invoke_arn = "support-reports-arn" }
    "tenant-setup"    = { function_name = "tenant-setup", invoke_arn = "tenant-setup-arn" }
  }
}

run "the_access_log_holds_no_path_query_address_or_header" {
  command = plan

  assert {
    condition = toset(values(jsondecode(aws_apigatewayv2_stage.this.access_log_settings[0].format))) == toset([
      "$context.requestId", "$context.requestTime", "$context.httpMethod", "$context.routeKey", "$context.status",
      "$context.responseLatency", "$context.integrationLatency", "$context.integrationStatus",
      "$context.integrationErrorMessage", "$context.error.message",
    ])
    error_message = "Only these fields: a path, query, address or header can hold a guest's token or personal data"
  }

  assert {
    condition     = length(regexall("(?i)path|query|ip|header|userAgent|authorizer", aws_apigatewayv2_stage.this.access_log_settings[0].format)) == 0
    error_message = "The access log must not name a path, query, address or header variable"
  }

  assert {
    condition     = aws_cloudwatch_log_group.access.name == "/aws/apigateway/dev-bsa-api" && aws_cloudwatch_log_group.access.retention_in_days == 14
    error_message = "The access log is kept 14 days in its own log group"
  }
}

run "the_critical_routes_exist" {
  command = plan

  assert {
    condition = toset(output.critical_route_keys) == toset([
      "POST /locations/{locationId}/reservations", "POST /locations/{locationId}/holds", "POST /order",
      "GET /locations/{locationId}/availability", "GET /locations/{locationId}/reservations", "GET /locations/{locationId}/orders",
      "POST /auth/login", "POST /auth/refresh",
    ])
    error_message = "Sign-in, booking and ordering must be watched"
  }
}

run "login_and_refresh_have_their_own_limits" {
  command = plan

  assert {
    condition = { for r in aws_apigatewayv2_stage.this.route_settings : r.route_key => [r.throttling_rate_limit, r.throttling_burst_limit] if startswith(r.route_key, "POST /auth/") } == {
      "POST /auth/login"    = [30, 60]
      "POST /auth/refresh"  = [80, 160]
      "POST /auth/{proxy+}" = [50, 100]
    }
    error_message = "A flood on one auth route must not stop the others"
  }

  assert {
    condition = (
      aws_apigatewayv2_route.manage_auth_login.route_key == "POST /auth/login"
      && aws_apigatewayv2_route.manage_auth_refresh.route_key == "POST /auth/refresh"
    )
    error_message = "Limits need routes of their own"
  }

  assert {
    condition     = toset(output.detailed_metric_route_keys) == toset(["POST /auth/login", "POST /auth/refresh", "POST /order", "POST /locations/{locationId}/reservations"])
    error_message = "Login, refresh, booking and ordering need their own metrics"
  }
}

run "login_and_refresh_stay_below_the_cognito_quota" {
  command = plan

  variables {
    refresh_throttle_rate_limit = 100
  }

  expect_failures = [var.refresh_throttle_rate_limit]
}
