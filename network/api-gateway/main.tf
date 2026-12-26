locals {
  api_name = var.environment == "prod" ? "bsa-api" : "${var.environment}-bsa-api"
}

resource "aws_apigatewayv2_api" "this" {
  name          = local.api_name
  protocol_type = "HTTP"

  # Authorization header is what carries the Cognito JWT - it has to be an
  # allowed header or the browser's preflight OPTIONS request fails before
  # the real request is ever sent.
  #
  # Origins: every tenant website lives on its own domain (restaurant.se,
  # <slug>.<platform_domain>), and tenants are added at runtime - a static
  # origin list would mean a Terraform change per customer. allowed_origins
  # is therefore ["*"] by default, which is safe for THIS API because it
  # never relies on cookies or other ambient credentials: every privileged
  # call carries an explicit bearer token (or the magic-link HMAC header),
  # which a foreign origin can't obtain. allow_credentials stays false, so
  # browsers never attach cookies cross-origin. Authorization is the
  # authorizer + the tenant check in each Lambda, not CORS.
  cors_configuration {
    allow_origins = var.allowed_origins
    allow_methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]
    # x-order-token: catering magic-link HMAC; x-manage-token: a guest's
    # reservation manage link. Sent as headers so they never land in access
    # logs or Referer headers.
    allow_headers = ["authorization", "content-type", "x-order-token", "x-manage-token"]
    max_age       = 300
  }

  tags = {
    Environment = var.environment
  }
}

# One line per request, to see which route failed and why. Never the path,
# query, address or headers: they can hold a guest's token or personal data.
locals {
  access_log_format = {
    requestId               = "$context.requestId"
    requestTime             = "$context.requestTime"
    httpMethod              = "$context.httpMethod"
    routeKey                = "$context.routeKey"
    status                  = "$context.status"
    responseLatency         = "$context.responseLatency"
    integrationLatency      = "$context.integrationLatency"
    integrationStatus       = "$context.integrationStatus"
    integrationErrorMessage = "$context.integrationErrorMessage"
    errorMessage            = "$context.error.message"
  }

  # Sign-in, booking and ordering: two 5xx in 5 minutes on these alarm
  # (monitoring/alerts). Read from the routes, so a renamed key fails the plan.
  critical_route_keys = [
    aws_apigatewayv2_route.create_pending_reservation["POST /locations/{locationId}/reservations"].route_key,
    aws_apigatewayv2_route.create_pending_reservation["POST /locations/{locationId}/holds"].route_key,
    aws_apigatewayv2_route.payment_intent.route_key,
    aws_apigatewayv2_route.get_availability.route_key,
    aws_apigatewayv2_route.get_reservation["GET /locations/{locationId}/reservations"].route_key,
    aws_apigatewayv2_route.manage_order_collection["GET"].route_key,
    aws_apigatewayv2_route.manage_auth_login.route_key,
    aws_apigatewayv2_route.manage_auth_refresh.route_key,
  ]
}

resource "aws_cloudwatch_log_group" "access" {
  name              = "/aws/apigateway/${local.api_name}"
  retention_in_days = 14

  tags = {
    Environment = var.environment
  }
}

# HTTP APIs need at least one stage to actually be invocable.
# auto_deploy means route/integration changes go live without a separate
# "create deployment" step - the appropriate choice here since this whole
# API is already only ever changed through Terraform, not the console.
resource "aws_apigatewayv2_stage" "this" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.access.arn
    format          = jsonencode(local.access_log_format)
  }

  # Throttling (steady requests per second / burst): a ceiling on how hard
  # anyone can push the API - and through it Lambda, DynamoDB and the
  # messages bookings send. These are PLATFORM-WIDE (every restaurant and
  # guest share them), so they are sized for the whole platform's peak,
  # not for one client. Every route gets the default; the public write
  # routes (booking, holds, orders, catering requests) a lower one, since
  # each also sends messages or opens a Stripe session. Per-client limits
  # (IP address, phone, e-mail) are in the application
  # (shared/request_guard.py) and the sites' AWS WAF bot check.
  default_route_settings {
    throttling_rate_limit  = var.throttle_rate_limit
    throttling_burst_limit = var.throttle_burst_limit
  }

  route_settings {
    route_key                = "POST /locations/{locationId}/reservations"
    throttling_rate_limit    = var.booking_throttle_rate_limit
    throttling_burst_limit   = var.booking_throttle_burst_limit
    detailed_metrics_enabled = true
  }

  # Table holds block tables for 15 minutes each: same low limit.
  route_settings {
    route_key              = "POST /locations/{locationId}/holds"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # A guest's change hold blocks tables for 15 minutes like a table hold.
  route_settings {
    route_key              = "POST /locations/{locationId}/reservations/{reservationId}/change"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # The public order form: same low limit as online booking (each order
  # also creates a Stripe Checkout Session).
  route_settings {
    route_key                = "POST /order"
    throttling_rate_limit    = var.booking_throttle_rate_limit
    throttling_burst_limit   = var.booking_throttle_burst_limit
    detailed_metrics_enabled = true
  }

  # The public catering request form.
  route_settings {
    route_key              = "POST /locations/{locationId}/catering/requests"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # The calculator's live price: each delivery quote can call Amazon Location.
  route_settings {
    route_key              = "POST /locations/{locationId}/catering/quote"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # Cookieless visit counter on every restaurant website: one request per
  # page view, nothing else. Its own ceiling so a flood of fake page views
  # can't eat the platform-wide default.
  route_settings {
    route_key              = "POST /t"
    throttling_rate_limit  = var.visit_throttle_rate_limit
    throttling_burst_limit = var.visit_throttle_burst_limit
  }

  # Welcome-offer sign-up (sends an email) and code checks: the low limit.
  route_settings {
    route_key              = "POST /m/signup"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  route_settings {
    route_key              = "POST /m/code"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # Staff login and token refresh each have their own limit, so a flood on one
  # auth route can't stop the others. Both count against Cognito's
  # account-wide UserAuthentication quota (see the variables).
  route_settings {
    route_key                = aws_apigatewayv2_route.manage_auth_login.route_key
    throttling_rate_limit    = var.login_throttle_rate_limit
    throttling_burst_limit   = var.login_throttle_rate_limit * 2
    detailed_metrics_enabled = true
  }

  route_settings {
    route_key                = aws_apigatewayv2_route.manage_auth_refresh.route_key
    throttling_rate_limit    = var.refresh_throttle_rate_limit
    throttling_burst_limit   = var.refresh_throttle_rate_limit * 2
    detailed_metrics_enabled = true
  }

  # The rest of /auth (challenge, logout, password reset): the low limit.
  route_settings {
    route_key              = "POST /auth/{proxy+}"
    throttling_rate_limit  = var.booking_throttle_rate_limit
    throttling_burst_limit = var.booking_throttle_burst_limit
  }

  # Kitchen printers (printing-routes.tf): their own ceiling, so a flood of
  # fake polls can't eat the platform-wide default.
  dynamic "route_settings" {
    for_each = toset(local.print_device_routes)
    content {
      route_key              = route_settings.value
      throttling_rate_limit  = var.print_device_throttle_rate_limit
      throttling_burst_limit = var.print_device_throttle_burst_limit
    }
  }

  # Feature routes with throttle = "public" (feature-routes.tf): the
  # same low limit as the public booking and order forms.
  dynamic "route_settings" {
    for_each = toset(local.feature_public_throttled_routes)
    content {
      route_key              = route_settings.value
      throttling_rate_limit  = var.booking_throttle_rate_limit
      throttling_burst_limit = var.booking_throttle_burst_limit
    }
  }

  # route_settings names a route by key - it has to exist first.
  depends_on = [aws_apigatewayv2_route.create_pending_reservation, aws_apigatewayv2_route.payment_intent,
    aws_apigatewayv2_route.catering_requests_post, aws_apigatewayv2_route.catering_quote_post, aws_apigatewayv2_route.marketing_public, aws_apigatewayv2_route.print_device, aws_apigatewayv2_route.feature,
  aws_apigatewayv2_route.manage_auth]

  tags = {
    Environment = var.environment
  }
}

# The one authorizer every JWT-protected route below points at. Validates
# tokens by fetching the user pool's public signing keys over HTTPS and
# checking the signature locally - no IAM role or AWS-side permission
# needed for this, since nothing privileged is being called (see the notes
# in security/iam/manage-auth for what *does* need real Cognito
# permissions - this isn't that).
resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.this.id
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]
  name             = "cognito-jwt"

  jwt_configuration {
    audience = [var.cognito_client_id]
    issuer   = "https://cognito-idp.${var.region}.amazonaws.com/${var.cognito_user_pool_id}"
  }
}

# Second authorizer, for /platform/* only: tokens from the OPERATOR user pool
# (storage/cognito-platform). A tenant-pool token - even an owner's - is
# rejected here by issuer before any Lambda runs; the platform-tenants Lambda
# then requires the platform_admin group.
resource "aws_apigatewayv2_authorizer" "platform" {
  api_id           = aws_apigatewayv2_api.this.id
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]
  name             = "platform-operator-jwt"

  jwt_configuration {
    audience = [var.platform_client_id]
    issuer   = "https://cognito-idp.${var.region}.amazonaws.com/${var.platform_user_pool_id}"
  }
}


# --- get-location ---

resource "aws_apigatewayv2_integration" "get_location" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.get_location_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "get_location" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}"
  target             = "integrations/${aws_apigatewayv2_integration.get_location.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "get_location_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.get_location_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- get-location ---
#
# Reuses the get-location integration/Lambda above instead of a separate
# function - GetLocationFn already handles the single-location read, and
# its IAM role is already read-only on the location table (Scan/GetItem/
# Query, not dynamodb:*), so no new integration, lambda_permission, or IAM
# change is needed: the existing lambda_permission's source_arn
# ("${execution_arn}/*/*") already covers this route too.

resource "aws_apigatewayv2_route" "list_locations" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations"
  target             = "integrations/${aws_apigatewayv2_integration.get_location.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}


# --- get-location: public-info ---
#
# Public route - customer-facing site (no auth required). Reuses the
# get_location integration and Lambda so no new function, integration, or
# IAM change is needed: the existing lambda_permission's source_arn
# ("${execution_arn}/*/*") already covers this route. The Lambda branches
# on the routeKey it receives to return only the public-safe fields
# (name, address, phone, email, openingHours) - internal fields such as
# createdBy and gracePeriodHours are never included in the response.

resource "aws_apigatewayv2_route" "get_location_public_info" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/public-info"
  target             = "integrations/${aws_apigatewayv2_integration.get_location.id}"
  authorization_type = "NONE"
}


# --- create-location ---

resource "aws_apigatewayv2_integration" "create_location" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.create_location_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "create_location" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations"
  target             = "integrations/${aws_apigatewayv2_integration.create_location.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "create_location_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.create_location_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- create-location ---
#
# Reuses the create-location integration/Lambda above instead of a
# separate function - that Lambda already handles both create and
# update, and its IAM role is already dynamodb:*, so no new integration
# or lambda_permission is needed: the existing one's source_arn
# ("${execution_arn}/*/*") already covers this route too.

resource "aws_apigatewayv2_route" "update_location" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}"
  target             = "integrations/${aws_apigatewayv2_integration.create_location.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}


# --- get-menu ---

resource "aws_apigatewayv2_integration" "get_menu" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.get_menu_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Public route - customers (no auth required)
resource "aws_apigatewayv2_route" "get_menu" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/menu"
  target             = "integrations/${aws_apigatewayv2_integration.get_menu.id}"
  authorization_type = "NONE"
}

# Staff route - JWT required; same get_menu Lambda handles both routes and
# uses the routeKey to decide whether to include inactive items.
resource "aws_apigatewayv2_route" "get_menu_staff_and_owner" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/menu/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.get_menu.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "get_menu_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.get_menu_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- manage-menu ---

resource "aws_apigatewayv2_integration" "manage_menu" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.manage_menu_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Same ANY-swallows-OPTIONS CORS bug as manage-user, same fix. Per
# LAMBDA_REFERENCE.md ("create/update/delete individual menu items or
# categories") this Lambda is write-only - reads go through the separate
# public get-menu function - so no GET route here. Confirm with whoever
# owns manage-menu before adding one.
locals {
  manage_menu_methods = ["POST", "PUT", "DELETE"]
}

resource "aws_apigatewayv2_route" "manage_menu" {
  for_each = toset(local.manage_menu_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /locations/{locationId}/menu/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.manage_menu.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "manage_menu_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.manage_menu_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- get-availability ---

resource "aws_apigatewayv2_integration" "get_availability" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.get_availability_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "get_availability" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/availability"
  target             = "integrations/${aws_apigatewayv2_integration.get_availability.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "get_availability_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.get_availability_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- create-pending-reservation ---

resource "aws_apigatewayv2_integration" "create_pending_reservation" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.create_pending_reservation_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Guests book without an account; staff phone/walk-in bookings use the
# tenant token. Same function - it dispatches on the route key.
locals {
  create_reservation_routes = {
    "POST /locations/{locationId}/reservations"        = "NONE"
    "POST /locations/{locationId}/reservations/manual" = "JWT"
    # Staff send the phone guest's card link again (same link, max 3 SMS).
    "POST /locations/{locationId}/reservations/{reservationId}/guarantee-link" = "JWT"
    # The guest finished the card form (card guarantee) - X-Manage-Token.
    "POST /locations/{locationId}/reservations/{reservationId}/confirm" = "NONE"
    # Table hold: the guest confirmed their table(s) - claimed for 15 min
    # while they fill in the form; DELETE lets go (X-Manage-Token).
    "POST /locations/{locationId}/holds"            = "NONE"
    "DELETE /locations/{locationId}/holds/{holdId}" = "NONE"
    # The guest changes party, time or table from the manage link
    # (X-Manage-Token): options, a 15 minute change hold (bot check as for
    # holds), the confirm that swaps the booking, letting the hold go.
    "GET /locations/{locationId}/reservations/{reservationId}/change"                   = "NONE"
    "POST /locations/{locationId}/reservations/{reservationId}/change"                  = "NONE"
    "POST /locations/{locationId}/reservations/{reservationId}/change/{holdId}/confirm" = "NONE"
    "DELETE /locations/{locationId}/reservations/{reservationId}/change/{holdId}"       = "NONE"
  }
}

resource "aws_apigatewayv2_route" "create_pending_reservation" {
  for_each = local.create_reservation_routes

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.create_pending_reservation.id}"
  authorization_type = each.value
  authorizer_id      = each.value == "JWT" ? aws_apigatewayv2_authorizer.cognito.id : null
}

resource "aws_lambda_permission" "create_pending_reservation_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.create_pending_reservation_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- get-reservation ---

resource "aws_apigatewayv2_integration" "get_reservation" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.get_reservation_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Staff day list + detail (JWT); the guest's own booking through the manage
# link (no account - the X-Manage-Token header is checked in the Lambda);
# the phone guest's short SMS card link /k/{code} (a random code, redirects
# only to the page stored with it; reached as restaurang.<domain>/api/k/...).
locals {
  get_reservation_routes = {
    "GET /locations/{locationId}/reservations"                       = "JWT"
    "GET /locations/{locationId}/reservations/{reservationId}"       = "JWT"
    "GET /locations/{locationId}/reservations/{reservationId}/guest" = "NONE"
    "GET /k/{code}"                                                  = "NONE"
  }
}

resource "aws_apigatewayv2_route" "get_reservation" {
  for_each = local.get_reservation_routes

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.get_reservation.id}"
  authorization_type = each.value
  authorizer_id      = each.value == "JWT" ? aws_apigatewayv2_authorizer.cognito.id : null
}

resource "aws_lambda_permission" "get_reservation_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.get_reservation_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- get-order ---

resource "aws_apigatewayv2_integration" "get_order" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.get_order_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Guest routes, public like the order form itself: whether the location
# takes orders right now, and the guest's
# order - that one only with the X-Order-Token the order was created with
# (checked in the Lambda; a wrong token answers 404).
resource "aws_apigatewayv2_route" "get_order" {
  for_each = toset([
    "GET /locations/{locationId}/ordering",
    "GET /locations/{locationId}/order-status/{orderId}",
  ])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.get_order.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "get_order_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.get_order_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- payment-intent ---
#
# Public/NONE, same as create-pending-reservation and cancel-reservation -
# customers never have Cognito accounts, so checkout can't sit behind the
# JWT authorizer.

resource "aws_apigatewayv2_integration" "payment_intent" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.payment_intent_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "payment_intent" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /order"
  target             = "integrations/${aws_apigatewayv2_integration.payment_intent.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "payment_intent_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.payment_intent_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- cancel-reservation ---

resource "aws_apigatewayv2_integration" "cancel_reservation" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.cancel_reservation_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# The guest cancels through the manage link (X-Manage-Token, checked in the
# Lambda). Restaurant cancellations go through mark-arrived's /status.
resource "aws_apigatewayv2_route" "cancel_reservation" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/reservations/{reservationId}/cancel"
  target             = "integrations/${aws_apigatewayv2_integration.cancel_reservation.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "cancel_reservation_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.cancel_reservation_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- mark-arrived ---

resource "aws_apigatewayv2_integration" "mark_arrived" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.mark_arrived_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Staff reservation actions: status changes (arrived / no-show / cancel /
# undo) and edits incl. moving to another table, time or day.
locals {
  staff_reservation_routes = [
    "POST /locations/{locationId}/reservations/{reservationId}/status",
    "PATCH /locations/{locationId}/reservations/{reservationId}",
    # Card-guarantee fees: charge / retry, refund (owner only, in the Lambda).
    "POST /locations/{locationId}/reservations/{reservationId}/payment",
  ]
}

resource "aws_apigatewayv2_route" "mark_arrived" {
  for_each = toset(local.staff_reservation_routes)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.mark_arrived.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "mark_arrived_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.mark_arrived_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- block-table ---

resource "aws_apigatewayv2_integration" "block_table" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.block_table_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "block_table" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/tables/{tableId}/block"
  target             = "integrations/${aws_apigatewayv2_integration.block_table.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "block_table_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.block_table_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- manage-layout-element ---

resource "aws_apigatewayv2_integration" "manage_layout_element" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.manage_layout_element_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Same ANY-swallows-OPTIONS CORS bug as manage-user, same fix. Per
# LAMBDA_REFERENCE.md this is genuine CRUD ("CRUD on individual floor-plan
# elements") with no separate read function for individual elements, so
# GET is included here (unlike manage-menu, where reads live elsewhere).
locals {
  manage_layout_element_methods = ["GET", "POST", "PUT", "DELETE"]
}

resource "aws_apigatewayv2_route" "manage_layout_element" {
  for_each = toset(local.manage_layout_element_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /locations/{locationId}/layout-elements/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.manage_layout_element.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "manage_layout_element_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.manage_layout_element_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- publish-layout ---

resource "aws_apigatewayv2_integration" "publish_layout" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.publish_layout_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "publish_layout" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/layout/publish"
  target             = "integrations/${aws_apigatewayv2_integration.publish_layout.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "publish_layout_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.publish_layout_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- list-layout-version ---

resource "aws_apigatewayv2_integration" "list_layout_version" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.list_layout_version_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "list_layout_version" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/layout/versions"
  target             = "integrations/${aws_apigatewayv2_integration.list_layout_version.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "list_layout_version_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.list_layout_version_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# --- archive-layout-version (DELETE) ---
#
# Soft-archive a specific layout version. Reuses the list-layout-version Lambda
# (same ECR image, same integration) - the Lambda branches on routeKey
# "DELETE /locations/{locationId}/layout/versions/{versionId}" to perform the
# archive write instead of a list read.
#
# The lambda_permission here is intentionally route-scoped (not the wildcard
# "/*/*" used by the GET list permission above) - this route carries a write
# operation and least-privilege applies at the permission boundary too.

resource "aws_apigatewayv2_route" "archive_layout_version" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "DELETE /locations/{locationId}/layout/versions/{versionId}"
  target             = "integrations/${aws_apigatewayv2_integration.list_layout_version.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "archive_layout_version_invoke" {
  statement_id  = "AllowAPIGatewayInvokeArchiveLayoutVersion"
  action        = "lambda:InvokeFunction"
  function_name = var.list_layout_version_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/DELETE/locations/*/layout/versions/*"
}

# --- list-layout-version: active layout (public) ---
#
# Public route - customer-facing site (no auth required). Reuses the
# list_layout_version integration and Lambda so no new function, integration,
# or IAM change is needed: the existing lambda_permission's source_arn
# ("${execution_arn}/*/*") already covers this route. The Lambda branches on
# the routeKey it receives to return only the floor-plan element fields
# (walls, tables, doors, windows) - version numbers, isCurrent, expiresAt,
# and audit fields are stripped before the response is sent.
#
# Note: floor area and the cash register are not stored in this table at all
# (they live only in the admin's browser); they will never appear in the
# response regardless of what fields are requested.

resource "aws_apigatewayv2_route" "get_active_layout" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/layout/active"
  target             = "integrations/${aws_apigatewayv2_integration.list_layout_version.id}"
  authorization_type = "NONE"
}


# --- activate-layout-version ---

resource "aws_apigatewayv2_integration" "activate_layout_version" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.activate_layout_version_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "activate_layout_version" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/layout/versions/{versionId}/activate"
  target             = "integrations/${aws_apigatewayv2_integration.activate_layout_version.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "activate_layout_version_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.activate_layout_version_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- pending-activation (PUT + DELETE) ---
# Both routes reuse the activate-layout-version integration and Lambda.
# No new integration or Lambda permission needed - the existing
# activate_layout_version_invoke permission covers all methods via /*/*.

resource "aws_apigatewayv2_route" "put_pending_activation" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/layout/pending-activation"
  target             = "integrations/${aws_apigatewayv2_integration.activate_layout_version.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_apigatewayv2_route" "delete_pending_activation" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "DELETE /locations/{locationId}/layout/pending-activation"
  target             = "integrations/${aws_apigatewayv2_integration.activate_layout_version.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}


# --- manage-auth ---

resource "aws_apigatewayv2_integration" "manage_auth" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.manage_auth_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Auth here is already NONE, so this route was never the source of the
# 401-on-preflight bug - but ANY still means an OPTIONS preflight gets
# proxied straight to the Lambda instead of getting the automatic,
# integration-free 204 API Gateway would otherwise answer with. That's
# fragile (every deploy of manage-auth has to also special-case OPTIONS
# and return a clean 2xx, or preflight breaks) and adds an unnecessary
# invocation on every preflight. Per LAMBDA_REFERENCE.md ("sign-in,
# MFA/challenge responses, token refresh") this is a POST-only API - no
# GET sub-paths expected.
locals {
  manage_auth_methods = ["POST"]
}

resource "aws_apigatewayv2_route" "manage_auth" {
  for_each = toset(local.manage_auth_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /auth/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.manage_auth.id}"
  authorization_type = "NONE"
}

# Routes of their own only for their limits (the stage above); the function is
# the same and reads the route key (manage-auth, _EXPLICIT_ROUTES).
resource "aws_apigatewayv2_route" "manage_auth_login" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /auth/login"
  target             = "integrations/${aws_apigatewayv2_integration.manage_auth.id}"
  authorization_type = "NONE"
}

resource "aws_apigatewayv2_route" "manage_auth_refresh" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /auth/refresh"
  target             = "integrations/${aws_apigatewayv2_integration.manage_auth.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "manage_auth_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.manage_auth_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- manage-user ---

resource "aws_apigatewayv2_integration" "manage_user" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.manage_user_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}


# NOTE: previously a single "ANY /users/{proxy+}" route. ANY matches every
# HTTP method literally, including OPTIONS - so the browser's CORS
# preflight for e.g. POST /users/invite was being routed here and
# rejected by the JWT authorizer (preflight requests never carry
# Authorization), breaking every cross-origin call to this resource.
# HTTP APIs handle preflight automatically via the api-level
# cors_configuration block above, but only for paths with no explicit
# route match - explicit method routes below (none of them OPTIONS)
# let that automatic, unauthenticated 204 response take over again for
# OPTIONS, while GET/POST/PUT/DELETE stay behind the JWT authorizer
# exactly as before. The for_each below already handles any further
# method manage-user grows - just add it to the list.
locals {
  manage_user_methods = ["GET", "POST", "PUT", "DELETE"]
}

resource "aws_apigatewayv2_route" "manage_user" {
  for_each = toset(local.manage_user_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /users/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.manage_user.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "manage_user_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.manage_user_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# --- list-users ---
#
# Reuses the manage-user integration/Lambda above instead of a separate
# function - GET /users/{proxy+} already covers "fetch/list staff
# profiles" per that Lambda's own purpose, so this is an additional path
# to the same handler, not new logic. No new aws_lambda_permission needed:
# manage_user_invoke's source_arn ("${execution_arn}/*/*") already covers
# this route too.

resource "aws_apigatewayv2_route" "list_users" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /list-users"
  target             = "integrations/${aws_apigatewayv2_integration.manage_user.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}


# --- pre-signed-url ---

resource "aws_apigatewayv2_integration" "pre_signed_url" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.pre_signed_url_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "pre_signed_url" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /menu-images/presigned-url"
  target             = "integrations/${aws_apigatewayv2_integration.pre_signed_url.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "pre_signed_url_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.pre_signed_url_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- manage-order ---
#
# Staff/owner order management (own tenant): the day's orders (GET on the
# collection), one order (GET .../{orderId}), kitchen status moves and
# cancel + refund (PUT .../{orderId}/status), pausing orders (PUT
# .../pause); old table QR code calls (.../table-codes) answer 410 in the
# Lambda, QR ordering at the table is off. All JWT-protected -
# guests never call this; their reads go through get-order and their
# orders are created by payment-intent. Reads live here (not in a public
# lambda) because a location's order list is operational data.

resource "aws_apigatewayv2_integration" "manage_order" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.manage_order_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

locals {
  manage_order_methods = ["GET", "POST", "PUT", "DELETE"]
}

# Collection route: GET /locations/{locationId}/orders?date=YYYY-MM-DD is
# the one-Query dashboard read; POST creates a staff-entered order.
resource "aws_apigatewayv2_route" "manage_order_collection" {
  for_each = toset(local.manage_order_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /locations/{locationId}/orders"
  target             = "integrations/${aws_apigatewayv2_integration.manage_order.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# Item routes: status updates / cancellation of one order by its key.
resource "aws_apigatewayv2_route" "manage_order" {
  for_each = toset(local.manage_order_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /locations/{locationId}/orders/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.manage_order.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "manage_order_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.manage_order_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# ── catering-settings ─────────────────────────────────────────────────────────
#
# Manages the cateringSettings map attribute embedded on the location item.
# GET is unauthenticated - customers need the settings to render the calculator
# (delivery window, minimum notice, etc.) without signing in.
# PUT is JWT-protected - only owners and staff can change these settings.

resource "aws_apigatewayv2_integration" "catering_settings" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_settings_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_settings_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/settings"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "NONE"
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_settings_put" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/catering/settings"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# Catering menu (issue 5): the guest reads the active dishes and packages;
# the owner reads all of them and writes (owner checked in the Lambda).
# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/menu"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "NONE"
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_dishes_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/menu/dishes"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_dishes_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/menu/dishes"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_dishes_put" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/catering/menu/dishes/{dishId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_dishes_delete" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "DELETE /locations/{locationId}/catering/menu/dishes/{dishId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_packages_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/menu/packages"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_packages_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/menu/packages"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_packages_put" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/catering/menu/packages/{packageId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-settings ---
resource "aws_apigatewayv2_route" "catering_menu_packages_delete" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "DELETE /locations/{locationId}/catering/menu/packages/{packageId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_settings.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "catering_settings_invoke" {
  statement_id  = "AllowAPIGatewayInvokeCateringSettings"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_settings_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# ── catering-discount-tiers ───────────────────────────────────────────────────
#
# Volume-based discount tiers per location. GET is unauthenticated so customers
# can see the tiers in the calculator before submitting a request. POST, PUT and
# DELETE are JWT-protected - only owners and staff manage the tier schedule.

resource "aws_apigatewayv2_integration" "catering_discount_tiers" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_discount_tiers_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# --- catering-discount-tiers ---
resource "aws_apigatewayv2_route" "catering_discount_tiers_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/discount-tiers"
  target             = "integrations/${aws_apigatewayv2_integration.catering_discount_tiers.id}"
  authorization_type = "NONE"
}

# --- catering-discount-tiers ---
resource "aws_apigatewayv2_route" "catering_discount_tiers_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/discount-tiers"
  target             = "integrations/${aws_apigatewayv2_integration.catering_discount_tiers.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-discount-tiers ---
resource "aws_apigatewayv2_route" "catering_discount_tiers_put" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/catering/discount-tiers/{tierId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_discount_tiers.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-discount-tiers ---
resource "aws_apigatewayv2_route" "catering_discount_tiers_delete" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "DELETE /locations/{locationId}/catering/discount-tiers/{tierId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_discount_tiers.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "catering_discount_tiers_invoke" {
  statement_id  = "AllowAPIGatewayInvokeCateringDiscountTiers"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_discount_tiers_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# ── catering-requests ─────────────────────────────────────────────────────────
#
# Customer-submitted catering enquiries and owner responses.
# POST is unauthenticated - customers submit requests without an account.
# GET is JWT-protected - only owners and staff can list a location's requests.
# Everything that happens to a request afterwards (adjust, send, decline,
# cancel, delivered) goes through catering-offer below; the former
# PATCH accept/reject route was removed with the offer workflow.

resource "aws_apigatewayv2_integration" "catering_requests" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_requests_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# --- catering-requests ---
resource "aws_apigatewayv2_route" "catering_requests_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests"
  target             = "integrations/${aws_apigatewayv2_integration.catering_requests.id}"
  authorization_type = "NONE"
}

# --- catering-requests ---
resource "aws_apigatewayv2_route" "catering_requests_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/requests"
  target             = "integrations/${aws_apigatewayv2_integration.catering_requests.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-requests ---
# The calculator's live price (issue 5, M2): the server is the only source of
# prices, the site only shows this answer. Per-IP limits in the handler
# (shared/request_guard.py); each delivery quote calls Amazon Location.
resource "aws_apigatewayv2_route" "catering_quote_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/quote"
  target             = "integrations/${aws_apigatewayv2_integration.catering_requests.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "catering_requests_invoke" {
  statement_id  = "AllowAPIGatewayInvokeCateringRequests"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_requests_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- catering-offer ---
#
# Owner side of the catering workflow. Every route is JWT-protected; the
# handler additionally checks that the caller's Cognito user belongs to
# {locationId} (the authorizer only proves the token is valid).

resource "aws_apigatewayv2_integration" "catering_offer" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_offer_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# Request detail for the owner: head item, every offer version and the audit log.

resource "aws_apigatewayv2_route" "catering_offer_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/requests/{requestId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Presigned download URL for an offer, signed agreement or invoice PDF.

resource "aws_apigatewayv2_route" "catering_offer_documents_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/requests/{requestId}/documents/{docId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Save an adjusted draft - every save is a new, immutable offer version.

resource "aws_apigatewayv2_route" "catering_offer_offer_put" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "PUT /locations/{locationId}/catering/requests/{requestId}/offer"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Step 1 of 3: lock offer version N (render the PDF, open the signing order,
# reserve the date's capacity). The customer does not get it yet.

resource "aws_apigatewayv2_route" "catering_offer_offer_version" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/offer/version"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Step 3 of 3: send version N to the customer, only once the restaurant has
# signed it with BankID (409 restaurant_signature_required otherwise).

resource "aws_apigatewayv2_route" "catering_offer_offer_send" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/offer/send"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Decline with a reason - releases any held capacity.

resource "aws_apigatewayv2_route" "catering_offer_decline" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/decline"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Restaurant-only cancellation of a confirmed order - Stripe refund (private) or credit note (company).

resource "aws_apigatewayv2_route" "catering_offer_cancel" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/cancel"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Owner-only refund of a paid order without cancelling it (full or partial).

resource "aws_apigatewayv2_route" "catering_offer_refund" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/refund"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Mark delivered/picked up - the order closes once it's also paid.

resource "aws_apigatewayv2_route" "catering_offer_delivered" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/delivered"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Invoice register for the dashboard (mirrored from Stripe).

resource "aws_apigatewayv2_route" "catering_offer_invoices_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/invoices"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# Record a Bankgiro payment - marks the Stripe invoice paid out of band.

resource "aws_apigatewayv2_route" "catering_offer_invoice_mark_paid" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/invoices/{invoiceId}/mark-paid"
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

# --- catering-offer ---
# The restaurant signs each offer version first (issue 5, C2): start the
# signing and poll it (BankID QR / app) or return from the provider's page.
resource "aws_apigatewayv2_route" "catering_offer_restaurant_sign" {
  for_each = toset([
    "POST /locations/{locationId}/catering/requests/{requestId}/restaurant-sign",
    "POST /locations/{locationId}/catering/requests/{requestId}/restaurant-sign/status",
  ])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.catering_offer.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "catering_offer_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_offer_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- catering-customer ---
#
# Customer side of the catering workflow, reached through the magic link -
# no account, so NONE at the gateway. The authentication boundary is the
# handler's check of the HMAC sent in the x-order-token header (see
# security/secrets/catering), scoped to exactly this location + request.

resource "aws_apigatewayv2_integration" "catering_customer" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_customer_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# The customer's view of their request/offer.

resource "aws_apigatewayv2_route" "catering_customer_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/requests/{requestId}/customer"
  target             = "integrations/${aws_apigatewayv2_integration.catering_customer.id}"
  authorization_type = "NONE"
}

# --- catering-customer ---
# Start BankID signing of the current offer version (terms must be accepted).

resource "aws_apigatewayv2_route" "catering_customer_sign" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/customer/sign"
  target             = "integrations/${aws_apigatewayv2_integration.catering_customer.id}"
  authorization_type = "NONE"
}

# The guest's other steps (magic-link token checked in the Lambda):
# polling the signing, simple acceptance without BankID (when the restaurant
# allows it), asking for changes, declining the offer.
resource "aws_apigatewayv2_route" "catering_customer_steps" {
  for_each = toset([
    "POST /locations/{locationId}/catering/requests/{requestId}/customer/sign/status",
    "POST /locations/{locationId}/catering/requests/{requestId}/customer/accept",
    "POST /locations/{locationId}/catering/requests/{requestId}/customer/change",
    "POST /locations/{locationId}/catering/requests/{requestId}/customer/reject",
  ])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.catering_customer.id}"
  authorization_type = "NONE"
}

# --- catering-customer ---
# Private customers: start (or retry) Stripe Checkout after signing.

resource "aws_apigatewayv2_route" "catering_customer_checkout" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /locations/{locationId}/catering/requests/{requestId}/customer/checkout"
  target             = "integrations/${aws_apigatewayv2_integration.catering_customer.id}"
  authorization_type = "NONE"
}

# --- catering-customer ---
# Presigned download URL for the customer's own offer or signed agreement.

resource "aws_apigatewayv2_route" "catering_customer_documents_get" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /locations/{locationId}/catering/requests/{requestId}/customer/documents/{docId}"
  target             = "integrations/${aws_apigatewayv2_integration.catering_customer.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "catering_customer_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_customer_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- catering-signing-webhook ---
#
# BankID signing provider callbacks. Unauthenticated at the gateway - the
# real authentication boundary is the handler's verification of the
# provider's callback signature with the webhookSecret in the
# signing-provider secret. Register this URL with the provider (output
# catering_signing_webhook_url) - or the handler passes it per signing order.

resource "aws_apigatewayv2_integration" "catering_signing_webhook" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.catering_signing_webhook_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "catering_signing_webhook_post" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /webhooks/signing/catering"
  target             = "integrations/${aws_apigatewayv2_integration.catering_signing_webhook.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "catering_signing_webhook_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.catering_signing_webhook_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- platform-tenants ---
#
# The operator dashboard's API: tenants, plans, domains, suspension,
# offboarding, operator accounts. Operator pool token checked by API Gateway,
# platform_admin group checked by the Lambda. Provisioning itself runs in Step Functions
# (orchestration/tenant-workflows) - this Lambda validates, writes the
# tenant row and starts the workflow.

locals {
  platform_tenants_routes = [
    "GET /platform/plans",
    "GET /platform/tenants",
    "POST /platform/tenants",
    "GET /platform/tenants/{tenantId}",
    "PATCH /platform/tenants/{tenantId}",
    "PUT /platform/tenants/{tenantId}/plan",
    "POST /platform/tenants/{tenantId}/suspend",
    "POST /platform/tenants/{tenantId}/resume",
    "POST /platform/tenants/{tenantId}/offboard",
    "POST /platform/tenants/{tenantId}/purge",
    "POST /platform/tenants/{tenantId}/restore",
    "POST /platform/tenants/{tenantId}/onboarding/retry",
    # Dev twin (dev only; prod answers 404): create or refresh the
    # customer's twin with test data (docs/DEV-TWINS.md)
    "POST /platform/tenants/{tenantId}/dev-twin",
    "POST /platform/tenants/{tenantId}/dev-twin/content",
    # Website tab: the restaurant's site repo (site-repo function)
    "GET /platform/tenants/{tenantId}/site",
    "POST /platform/tenants/{tenantId}/site/retry",
    "POST /platform/tenants/{tenantId}/site/invite",
    "POST /platform/tenants/{tenantId}/site/redeploy",
    "POST /platform/tenants/{tenantId}/site/archive",
    "POST /platform/tenants/{tenantId}/site/mount",
    "GET /platform/tenants/{tenantId}/users",
    "POST /platform/tenants/{tenantId}/owners",
    # Users tab: every sign-in account, owners and staff
    "POST /platform/tenants/{tenantId}/users",
    "PATCH /platform/tenants/{tenantId}/users/{userId}",
    "DELETE /platform/tenants/{tenantId}/users/{userId}",
    "POST /platform/tenants/{tenantId}/users/{userId}/disable",
    "POST /platform/tenants/{tenantId}/users/{userId}/enable",
    "POST /platform/tenants/{tenantId}/users/{userId}/resend-invite",
    "POST /platform/tenants/{tenantId}/users/{userId}/reset-two-step",
    "GET /platform/tenants/{tenantId}/locations",
    "POST /platform/tenants/{tenantId}/locations",
    "PATCH /platform/tenants/{tenantId}/locations/{locationId}",
    "DELETE /platform/tenants/{tenantId}/locations/{locationId}",
    # Printer status per location (customer list badge, Locations tab) and
    # the operator's add, rename, test print and remove (Print table)
    "GET /platform/printers",
    "GET /platform/tenants/{tenantId}/printers",
    "POST /platform/tenants/{tenantId}/locations/{locationId}/printers",
    "PATCH /platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}",
    "DELETE /platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}",
    "POST /platform/tenants/{tenantId}/locations/{locationId}/printers/{deviceId}/test",
    # Notifications (the bell): a restaurant finished Kom igång (tenant-setup writes the rows)
    "GET /platform/notices",
    "POST /platform/notices/seen",
    "POST /platform/tenants/{tenantId}/domains",
    "DELETE /platform/tenants/{tenantId}/domains/{domain}",
    # Domains we run DNS for: search + buy (registreringsbevis for .se), or
    # connect an existing domain by moving its DNS to Route 53
    "GET /platform/domains/search",
    "GET /platform/domains/dns-scan",
    "POST /platform/tenants/{tenantId}/domains/documents",
    "POST /platform/tenants/{tenantId}/domains/registrations",
    "POST /platform/tenants/{tenantId}/domains/connections",
    "GET /platform/tenants/{tenantId}/zones/{domain}/document",
    "GET /platform/tenants/{tenantId}/zones/{domain}/transfer",
    "POST /platform/tenants/{tenantId}/zones/{domain}/transfer",
    # Own domains: the three ways in (buy above; move to Booqy, keep the
    # registrar with DNS records; connect = name servers above) and the
    # order's actions. simulate: the dev console only (refused in prod).
    "GET /platform/domains/tlds",
    "GET /platform/domains/transfer-check",
    "POST /platform/tenants/{tenantId}/domains/transfers",
    "POST /platform/tenants/{tenantId}/domains/records",
    "DELETE /platform/tenants/{tenantId}/zones/{domain}",
    "POST /platform/tenants/{tenantId}/zones/{domain}/check",
    "POST /platform/tenants/{tenantId}/zones/{domain}/retry",
    "POST /platform/tenants/{tenantId}/zones/{domain}/notify",
    "POST /platform/tenants/{tenantId}/zones/{domain}/auth-code",
    "POST /platform/tenants/{tenantId}/zones/{domain}/simulate",
    "POST /platform/tenants/{tenantId}/stripe/account-link",
    "POST /platform/tenants/{tenantId}/stripe/sync",
    # Operator accounts (the operator pool itself) - every operator has the
    # same rights, including managing other operators.
    "GET /platform/operators",
    "POST /platform/operators",
    "PATCH /platform/operators/{username}",
    "DELETE /platform/operators/{username}",
    "POST /platform/operators/{username}/resend-invite",
    # Dev mail outbox (var.mail_outbox) - {"enabled": false} when it's off
    "GET /platform/outbox",
    "GET /platform/outbox/{messageId}",
    # News to the restaurant owners (Mail page): brand template, preview, send
    "GET /platform/mail/template",
    "PUT /platform/mail/template",
    "POST /platform/mail/preview",
    "GET /platform/mail/recipients",
    "GET /platform/mail/newsletters",
    "POST /platform/mail/newsletters",
    "GET /platform/mail/newsletters/{newsletterId}",
    # Finance: the customers' subscriptions (Stripe Billing on the platform
    # account) and the Finance page (revenue, AWS cost, margin per customer)
    "GET /platform/finance/overview",
    "GET /platform/finance/tenants/{tenantId}",
    "POST /platform/finance/rebuild",
    "POST /platform/finance/stripe-sync",
    "GET /platform/tenants/{tenantId}/billing",
    "POST /platform/tenants/{tenantId}/billing/subscription",
    "PATCH /platform/tenants/{tenantId}/billing/subscription",
    "POST /platform/tenants/{tenantId}/billing/card-link",
    "POST /platform/tenants/{tenantId}/billing/invoices/{invoiceId}/remind",
    "POST /platform/tenants/{tenantId}/billing/invoice",
    "POST /platform/tenants/{tenantId}/billing/credit-notes",
    "GET /platform/finance/invoices",
    "POST /platform/finance/invoicing",
    # AWS costs page: the monthly cost report (pop-up, SIE / PDF / CSV) and
    # its automatic upload to the company's Google Drive
    "GET /platform/cost-report",
    "POST /platform/cost-report/seen",
    "GET /platform/cost-report/file",
    "GET /platform/cost-report/drive",
    "POST /platform/cost-report/drive/connect",
    "POST /platform/cost-report/drive/callback",
    "POST /platform/cost-report/drive/disconnect",
    "POST /platform/cost-report/drive/upload",
    # Website page: booqy.se's cookieless statistics (site-analytics/)
    "GET /platform/website",
    # The signed-in operator's background image library (user-backdrops)
    "GET /platform/me/backdrops",
    "POST /platform/me/backdrops/upload",
    "POST /platform/me/backdrops/{id}/complete",
    "PUT /platform/me/backdrops/selected",
    "DELETE /platform/me/backdrops/{id}",
    # The signed-in operator's profile picture (user-backdrops bucket, console/<sub>/avatar.webp)
    "GET /platform/me/avatar",
    "POST /platform/me/avatar/upload",
    "POST /platform/me/avatar/complete",
    "DELETE /platform/me/avatar",
    # Booqy support access to a restaurant's admin (SUPER-ACCESS.md)
    "GET /platform/tenants/{tenantId}/booqy-access",
    "POST /platform/tenants/{tenantId}/booqy-access/grants",
    "DELETE /platform/tenants/{tenantId}/booqy-access/grants/{operator}",
    "POST /platform/tenants/{tenantId}/booqy-access/sessions",
    "DELETE /platform/tenants/{tenantId}/booqy-access/sessions/{sessionId}",
  ]
}

resource "aws_apigatewayv2_integration" "platform_tenants" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.platform_tenants_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# No authorization_scopes: Booqy Console signs operators in inside the app
# (Cognito SRP via Amplify), and Cognito only puts custom scopes such as
# platform/admin into tokens issued by its hosted OAuth flow. The authorizer
# still only accepts access tokens from the OPERATOR pool for the Booqy Console
# app client (issuer + client id), and the Lambda rejects any caller not in
# the platform_admin group.
resource "aws_apigatewayv2_route" "platform_tenants" {
  for_each = toset(local.platform_tenants_routes)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.platform_tenants.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.platform.id
}

resource "aws_lambda_permission" "platform_tenants_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.platform_tenants_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- tenant-account ---
#
# An owner's own tenant: plan, usage, domains, Stripe onboarding status;
# edit sender name/reply-to/branding; fresh Stripe onboarding link. Tenant
# pool token - the handler reads tenant_id from the token, never from the
# request, and requires role owner_user for anything but GET.

locals {
  tenant_account_routes = [
    "GET /tenant",
    "PATCH /tenant",
    "POST /tenant/stripe/account-link",
    # Booqy support access: who is added, open sessions and what they did
    "GET /tenant/booqy-access",
  ]
}

resource "aws_apigatewayv2_integration" "tenant_account" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.tenant_account_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "tenant_account" {
  for_each = toset(local.tenant_account_routes)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.tenant_account.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "tenant_account_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.tenant_account_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# --- insights ---
#
# Statistik in the admin app: a restaurant's own figures for a period
# (rolled-up days plus today). Tenant pool token - the tenant comes from the
# token, locations are checked against it, staff see only their own
# location and no amounts.

locals {
  insights_routes = [
    "GET /insights",
  ]
}

resource "aws_apigatewayv2_integration" "insights" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.insights_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "insights" {
  for_each = toset(local.insights_routes)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.insights.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "insights_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.insights_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# --- tenant-site-config ---
#
# Public bootstrap call every tenant website makes on load:
# GET /site-config?host=<window.location.hostname> -> which tenant this site
# is, its locations, branding, enabled features. The site template is the
# same for every tenant; only the hostname differs.

resource "aws_apigatewayv2_integration" "tenant_site_config" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.tenant_site_config_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "tenant_site_config" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /site-config"
  target             = "integrations/${aws_apigatewayv2_integration.tenant_site_config.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "tenant_site_config_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.tenant_site_config_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}


# -- marketing --------------------------------------------------------------
#
# Owner API for the "Marknadsföring" section (plan feature "marketing"):
# statistics, templates, campaigns, subscribers. Explicit methods, not ANY,
# so CORS preflight (OPTIONS) is answered by the API (see manage-user).

resource "aws_apigatewayv2_integration" "marketing" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.marketing_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# --- marketing ---
locals {
  marketing_methods = ["GET", "POST", "PUT", "DELETE"]
}

resource "aws_apigatewayv2_route" "marketing" {
  for_each = toset(local.marketing_methods)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "${each.value} /marketing/{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.marketing.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_lambda_permission" "marketing_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.marketing_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# -- marketing-public -------------------------------------------------------
#
# Unauthenticated by design:
#   POST /t                visit counter from restaurant websites (no cookies,
#                          no IP stored; aggregated per day)
#   GET  /m/c/{token}      click in a campaign email -> redirect (HMAC-signed)
#   GET  /m/u/{token}      unsubscribe page (HMAC-signed)
#   POST /m/u/{token}      unsubscribe, incl. RFC 8058 one-click from mail apps
#   GET  /m/offer          the welcome offer card's settings
#   POST /m/signup         welcome offer sign-up (the sites' AWS WAF bot check + per-IP/address limits)
#   POST /m/code           check a discount code before checkout
#   GET|POST /m/s/{token}  confirm a welcome-offer sign-up (double opt-in, signed)
# Email links reach these through the admin app's /api (restaurang.<domain>).

resource "aws_apigatewayv2_integration" "marketing_public" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = var.marketing_public_invoke_arn
  integration_method     = "POST" # Lambda proxy integrations always invoke via POST, regardless of the route's own method
  payload_format_version = "2.0"
}

# --- marketing-public ---
locals {
  marketing_public_routes = ["POST /t", "GET /m/c/{token}", "GET /m/u/{token}", "POST /m/u/{token}",
  "GET /m/offer", "POST /m/signup", "POST /m/code", "GET /m/s/{token}", "POST /m/s/{token}"]
}

resource "aws_apigatewayv2_route" "marketing_public" {
  for_each = toset(local.marketing_public_routes)

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.marketing_public.id}"
  authorization_type = "NONE"
}

resource "aws_lambda_permission" "marketing_public_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = var.marketing_public_function_name
  qualifier     = var.lambda_alias_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}
