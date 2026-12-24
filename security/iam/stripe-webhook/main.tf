# Execution role for the StripeWebhookFn Lambda.
#
# Read-only on location, full access on reservation - this Lambda reacts
# to Stripe events (e.g. setup_intent.succeeded, payment succeeded/failed)
# and updates the matching reservation's status and Stripe reference IDs.
#
# Also full access to payment delinquency - this is the Lambda that marks
# a debt record paid once the customer completes payment via the Stripe
# Payment Link sent after a failed no-show/late-cancel charge.

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "stripe-webhook" : "${var.environment}-stripe-webhook"
}

resource "aws_iam_role" "this" {
  name = "${local.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "lambda.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy" "dynamodb_read" {
  name = "location-table-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadLocationTable"
        Effect = "Allow"
        Action = [
          "dynamodb:Scan",
          "dynamodb:GetItem",
          "dynamodb:Query",
        ]
        Resource = "${var.location_table_arn}"
      }
    ]
  })
}

resource "aws_iam_role_policy" "dynamodb_full" {
  name = "reservation-table-full-access"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ItemAccessReservationTable"
        Effect = "Allow"
        Action = [
          "dynamodb:BatchGetItem",
          "dynamodb:DeleteItem",
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query",
          "dynamodb:UpdateItem",
        ]
        Resource = "${var.reservation_table_arn}"
      }
    ]
  })
}

resource "aws_iam_role_policy" "payment_delinquency_full" {
  name = "payment-delinquency-full-access"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ItemAccessPaymentDelinquencyTable"
        Effect = "Allow"
        Action = [
          "dynamodb:BatchGetItem",
          "dynamodb:DeleteItem",
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query",
          "dynamodb:UpdateItem",
        ]
        Resource = "${var.payment_delinquency_table_arn}"
      }
    ]
  })
}

# Reads this endpoint's Stripe signing secret from Secrets Manager (written
# there by payments/stripe) - only this one secret.
resource "aws_iam_role_policy" "webhook_secret" {
  name = "stripe-webhook-secret-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadStripeWebhookSigningSecret"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = "${var.webhook_secret_arn}"
      }
    ]
  })
}

# Platform Stripe API key (security/secrets/platform), read on
# charge.dispute.closed to fetch the disputed PaymentIntent - only this one secret.
resource "aws_iam_role_policy" "stripe_api_key" {
  name = "stripe-api-key-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadPlatformStripeApiKey"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.stripe_secret_arn
      }
    ]
  })
}

# Scoped to exactly this function's own log group - not logs:* on everything.
#
# No logs:CreateLogGroup: the function module creates the log group with an
# explicit retention period.
resource "aws_iam_role_policy" "logs" {
  name = "cloudwatch-logs"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "WriteOwnLogGroup"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents",
        ]
        Resource = "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.function_name}:*"
      }
    ]
  })
}

# A pending booking made from a table hold is confirmed here when the guest
# closed the page after adding the card: the hold's slot rows are kept in the
# same transaction.
resource "aws_iam_role_policy" "slot_occupancy" {
  name = "slot-occupancy-keep-hold"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "KeepHeldTables"
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = var.slot_occupancy_table_arn
      }
    ]
  })
}
