variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "region" {
  description = "AWS region this API Gateway and its Cognito user pool live in - used to build the JWT authorizer's issuer URL"
  type        = string
  sensitive   = false
}

variable "cognito_user_pool_id" {
  description = "ID of the Cognito user pool whose tokens the JWT authorizer accepts"
  type        = string
  sensitive   = true
}

variable "cognito_client_id" {
  description = "ID of the Cognito app client - set as the JWT authorizer's audience, so tokens issued for a different client are rejected"
  type        = string
  sensitive   = true
}

variable "allowed_origins" {
  description = "Origins allowed to call this API cross-origin. [\"*\"] for a multi-tenant platform (tenant sites live on domains added at runtime) - safe because the API uses bearer tokens, never cookies"
  type        = list(string)
  sensitive   = false
}

variable "get_location_function_name" {
  description = "Name of the get-location Lambda (compute/lambda/get-location) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "get_location_invoke_arn" {
  description = "Invoke ARN of the get-location Lambda (compute/lambda/get-location) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "create_location_function_name" {
  description = "Name of the create-location Lambda (compute/lambda/create-location) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "create_location_invoke_arn" {
  description = "Invoke ARN of the create-location Lambda (compute/lambda/create-location) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "get_menu_function_name" {
  description = "Name of the get-menu Lambda (compute/lambda/get-menu) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "get_menu_invoke_arn" {
  description = "Invoke ARN of the get-menu Lambda (compute/lambda/get-menu) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "manage_menu_function_name" {
  description = "Name of the manage-menu Lambda (compute/lambda/manage-menu) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "manage_menu_invoke_arn" {
  description = "Invoke ARN of the manage-menu Lambda (compute/lambda/manage-menu) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "get_availability_function_name" {
  description = "Name of the get-availability Lambda (compute/lambda/get-availability) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "get_availability_invoke_arn" {
  description = "Invoke ARN of the get-availability Lambda (compute/lambda/get-availability) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "create_pending_reservation_function_name" {
  description = "Name of the create-pending-reservation Lambda (compute/lambda/create-pending-reservation) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "create_pending_reservation_invoke_arn" {
  description = "Invoke ARN of the create-pending-reservation Lambda (compute/lambda/create-pending-reservation) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "get_reservation_function_name" {
  description = "Name of the get-reservation Lambda (compute/lambda/get-reservation) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "get_reservation_invoke_arn" {
  description = "Invoke ARN of the get-reservation Lambda (compute/lambda/get-reservation) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "get_order_function_name" {
  description = "Name of the get-order Lambda (compute/lambda/get-order) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "get_order_invoke_arn" {
  description = "Invoke ARN of the get-order Lambda (compute/lambda/get-order) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "payment_intent_function_name" {
  description = "Name of the payment-intent Lambda (compute/lambda/payment-intent) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "payment_intent_invoke_arn" {
  description = "Invoke ARN of the payment-intent Lambda (compute/lambda/payment-intent) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "cancel_reservation_function_name" {
  description = "Name of the cancel-reservation Lambda (compute/lambda/cancel-reservation) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "cancel_reservation_invoke_arn" {
  description = "Invoke ARN of the cancel-reservation Lambda (compute/lambda/cancel-reservation) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "mark_arrived_function_name" {
  description = "Name of the mark-arrived Lambda (compute/lambda/mark-arrived) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "mark_arrived_invoke_arn" {
  description = "Invoke ARN of the mark-arrived Lambda (compute/lambda/mark-arrived) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "block_table_function_name" {
  description = "Name of the block-table Lambda (compute/lambda/block-table) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "block_table_invoke_arn" {
  description = "Invoke ARN of the block-table Lambda (compute/lambda/block-table) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "manage_layout_element_function_name" {
  description = "Name of the manage-layout-element Lambda (compute/lambda/manage-layout-element) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "manage_layout_element_invoke_arn" {
  description = "Invoke ARN of the manage-layout-element Lambda (compute/lambda/manage-layout-element) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "publish_layout_function_name" {
  description = "Name of the publish-layout Lambda (compute/lambda/publish-layout) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "publish_layout_invoke_arn" {
  description = "Invoke ARN of the publish-layout Lambda (compute/lambda/publish-layout) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "list_layout_version_function_name" {
  description = "Name of the list-layout-version Lambda (compute/lambda/list-layout-version) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "list_layout_version_invoke_arn" {
  description = "Invoke ARN of the list-layout-version Lambda (compute/lambda/list-layout-version) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "activate_layout_version_function_name" {
  description = "Name of the activate-layout-version Lambda (compute/lambda/activate-layout-version) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "activate_layout_version_invoke_arn" {
  description = "Invoke ARN of the activate-layout-version Lambda (compute/lambda/activate-layout-version) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "manage_auth_function_name" {
  description = "Name of the manage-auth Lambda (compute/lambda/manage-auth) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "manage_auth_invoke_arn" {
  description = "Invoke ARN of the manage-auth Lambda (compute/lambda/manage-auth) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "manage_user_function_name" {
  description = "Name of the manage-user Lambda (compute/lambda/manage-user) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "manage_user_invoke_arn" {
  description = "Invoke ARN of the manage-user Lambda (compute/lambda/manage-user) - the integration target for its route"
  type        = string
  sensitive   = true
}

variable "pre_signed_url_function_name" {
  description = "Name of the pre-signed-url Lambda (compute/lambda/pre-signed-url) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}

variable "pre_signed_url_invoke_arn" {
  description = "Invoke ARN of the pre-signed-url Lambda (compute/lambda/pre-signed-url) - the integration target for its route"
  type        = string
  sensitive   = true
}
variable "manage_order_function_name" {
  type        = string
  description = "Name of the ManageOrderFn Lambda - for the invoke permission on the JWT-protected order-management routes"
  sensitive   = false
}
variable "manage_order_invoke_arn" {
  type        = string
  description = "Invoke ARN of the ManageOrderFn Lambda - integration target of the /locations/{locationId}/orders routes"
  sensitive   = false
}
variable "table_order_function_name" {
  type        = string
  description = "Name of the TableOrderFn Lambda (staff order taking at the table)"
  sensitive   = false
}
variable "table_order_invoke_arn" {
  type        = string
  description = "Invoke ARN (live alias) of the TableOrderFn Lambda - integration target of the /locations/{locationId}/table-orders routes"
  sensitive   = false
}
variable "catering_settings_function_name" {
  description = "Name of the catering-settings Lambda (compute/lambda/catering-settings) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_settings_invoke_arn" {
  description = "Invoke ARN of the catering-settings Lambda (compute/lambda/catering-settings) - the integration target for its routes"
  type        = string
  sensitive   = true
}
variable "catering_discount_tiers_function_name" {
  description = "Name of the catering-discount-tiers Lambda (compute/lambda/catering-discount-tiers) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_discount_tiers_invoke_arn" {
  description = "Invoke ARN of the catering-discount-tiers Lambda (compute/lambda/catering-discount-tiers) - the integration target for its routes"
  type        = string
  sensitive   = true
}
variable "catering_requests_function_name" {
  description = "Name of the catering-requests Lambda (compute/lambda/catering-requests) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_requests_invoke_arn" {
  description = "Invoke ARN of the catering-requests Lambda (compute/lambda/catering-requests) - the integration target for its routes"
  type        = string
  sensitive   = true
}
variable "catering_offer_function_name" {
  description = "Name of the catering-offer Lambda (compute/lambda/catering-offer) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_offer_invoke_arn" {
  description = "Invoke ARN of the catering-offer Lambda (compute/lambda/catering-offer) - the integration target for its routes"
  type        = string
  sensitive   = true
}
variable "catering_customer_function_name" {
  description = "Name of the catering-customer Lambda (compute/lambda/catering-customer) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_customer_invoke_arn" {
  description = "Invoke ARN of the catering-customer Lambda (compute/lambda/catering-customer) - the integration target for its routes"
  type        = string
  sensitive   = true
}
variable "catering_signing_webhook_function_name" {
  description = "Name of the catering-signing-webhook Lambda (compute/lambda/catering-signing-webhook) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "catering_signing_webhook_invoke_arn" {
  description = "Invoke ARN of the catering-signing-webhook Lambda (compute/lambda/catering-signing-webhook) - the integration target for its routes"
  type        = string
  sensitive   = true
}

variable "platform_user_pool_id" {
  description = "ID of the operator Cognito user pool (storage/cognito-platform) - issuer of the platform authorizer"
  type        = string
  sensitive   = false
}

variable "platform_client_id" {
  description = "App client ID of the platform admin app (operator pool) - audience of the platform authorizer"
  type        = string
  sensitive   = false
}


variable "platform_tenants_function_name" {
  description = "Name of the platform-tenants Lambda"
  type        = string
  sensitive   = false
}

variable "platform_tenants_invoke_arn" {
  description = "Invoke ARN of the platform-tenants Lambda"
  type        = string
  sensitive   = false
}

variable "tenant_account_function_name" {
  description = "Name of the tenant-account Lambda"
  type        = string
  sensitive   = false
}

variable "tenant_account_invoke_arn" {
  description = "Invoke ARN of the tenant-account Lambda"
  type        = string
  sensitive   = false
}

variable "insights_function_name" {
  description = "Name of the insights Lambda"
  type        = string
  sensitive   = false
}

variable "insights_invoke_arn" {
  description = "Invoke ARN of the insights Lambda"
  type        = string
  sensitive   = false
}

variable "tenant_site_config_function_name" {
  description = "Name of the tenant-site-config Lambda"
  type        = string
  sensitive   = false
}

variable "tenant_site_config_invoke_arn" {
  description = "Invoke ARN of the tenant-site-config Lambda"
  type        = string
  sensitive   = false
}

variable "lambda_alias_name" {
  description = "Alias every Lambda is invoked through (compute/lambda/*/alias.tf) - resource-policy permissions must be granted on it"
  type        = string
  default     = "live"
}

variable "throttle_rate_limit" {
  description = "Default steady-state requests per second per route, ALL tenants and guests together (kitchen screens, booking lists, menus, availability). A platform-wide ceiling, not a per-client limit - those are in shared/request_guard.py. Keep under the account's Lambda concurrency (avg duration x rate). Costs nothing while idle; it also caps the bill if someone floods the API"
  type        = number
  sensitive   = false
  default     = 500
}

variable "throttle_burst_limit" {
  description = "Default burst (requests) per route"
  type        = number
  sensitive   = false
  default     = 1000
}

# Cognito's UserAuthentication quota is 120 requests per second per account
# (Service Quotas, both accounts, 2026-12-25). InitiateAuth (login) and
# GetTokensFromRefreshToken (refresh) share it, so the two limits together
# stay below it.
variable "login_throttle_rate_limit" {
  description = "Steady requests per second for POST /auth/login, all restaurants together (burst: twice this)"
  type        = number
  sensitive   = false
  default     = 30
}

variable "refresh_throttle_rate_limit" {
  description = "Steady requests per second for POST /auth/refresh, all restaurants together (burst: twice this)"
  type        = number
  sensitive   = false
  default     = 80

  validation {
    condition     = var.refresh_throttle_rate_limit + var.login_throttle_rate_limit < 120
    error_message = "Login and refresh together must stay below Cognito's UserAuthentication quota (120 requests per second)."
  }
}

variable "booking_throttle_rate_limit" {
  description = "Steady-state requests per second for EACH public write route (online booking, table holds, food orders, catering requests) - all restaurants and guests together, so it must cover the platform's peak (Friday dinner rush). Abuse is stopped per IP / phone / e-mail and by the sites' AWS WAF bot check, not here"
  type        = number
  sensitive   = false
  default     = 50
}

variable "booking_throttle_burst_limit" {
  description = "Burst (requests) for each public write route"
  type        = number
  sensitive   = false
  default     = 100
}
variable "marketing_function_name" {
  description = "Name of the marketing Lambda (marketing module) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "marketing_invoke_arn" {
  description = "Invoke ARN of the marketing Lambda's live alias - the integration target for /marketing/{proxy+}"
  type        = string
  sensitive   = true
}
variable "marketing_public_function_name" {
  description = "Name of the marketing-public Lambda (marketing module) - granted permission to be invoked by this API"
  type        = string
  sensitive   = false
}
variable "marketing_public_invoke_arn" {
  description = "Invoke ARN of the marketing-public Lambda's live alias - the integration target for /t and /m/*"
  type        = string
  sensitive   = true
}
variable "visit_throttle_rate_limit" {
  description = "Steady requests per second for POST /t (visit counter, every restaurant website together)"
  type        = number
  default     = 50
}
variable "visit_throttle_burst_limit" {
  description = "Burst for POST /t"
  type        = number
  default     = 100
}


variable "feature_integrations" {
  description = "Feature API Lambdas (root local.feature_api_integrations): feature id => live alias function name and invoke ARN. Empty until a feature ships; feature-routes.tf creates one integration and permission per entry."
  type = map(object({
    function_name = string
    invoke_arn    = string
  }))
  default = {}
}
