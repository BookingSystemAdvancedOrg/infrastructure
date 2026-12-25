# Execution role for the mark-arrived Lambda.
#
# One invoke: a reserved booking that staff grow past the card threshold
# texts the guest its card link through notification:live (RequestResponse,
# the staff see whether it went out). Only the JWT PATCH route sends; the
# text and the recipient are built server-side from the booking (its own
# Nordic mobile), at most 3 per booking (cardLinkSends), under the existing
# sms_monthly_spend_limit_usd.
#
# DynamoDB: only the item-level actions the function's code calls (application repo:
# functions/<name>/app.py and the shared modules it imports) - no table-
# level actions (DeleteTable, UpdateTable, backups, TTL...). Add an action
# here when the code starts calling a new one.

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "mark-arrived" : "${var.environment}-mark-arrived"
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

# Releasing / moving a booking's table holds: the hold rows and the per
# table and date lock counters live in Slot Occupancy (written in one
# transaction with the reservation row).
resource "aws_iam_role_policy" "slot_occupancy" {
  name = "slot-occupancy-holds"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TableHoldsAndLocks"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:BatchGetItem",
          "dynamodb:Query",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:ConditionCheckItem",
        ]
        Resource = "${var.slot_occupancy_table_arn}"
      },
      {
        Sid    = "ReadPublishedLayouts"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:Query",
        ]
        Resource = "${var.published_layout_snapshot_table_arn}"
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

# Card-guarantee fees: no-show charges, retries and refunds on the
# restaurant's connected account, with the platform key.
resource "aws_iam_role_policy" "stripe_secret" {
  name = "stripe-secret-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadPlatformStripeKey"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.stripe_secret_arn
      }
    ]
  })
}

# The card link SMS of a booking that grew past the card threshold:
# notification's live alias only, not the function or "*" (the same
# statement as create-pending-reservation's).
resource "aws_iam_role_policy" "notification_invoke" {
  name = "send-card-link-sms"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "InvokeNotification"
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = var.notification_function_arn
      }
    ]
  })
}

# Whether the month's SMS allowance is used up (SMSMONTH# rows,
# shared/sms_quota.py): staff are told "Har fått besked" only when an SMS
# could be sent. Read only; notification does the counting.
resource "aws_iam_role_policy" "finance_sms_month_read" {
  name = "finance-sms-month-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadSmsMonth"
        Effect   = "Allow"
        Action   = "dynamodb:GetItem"
        Resource = var.finance_table_arn
      }
    ]
  })
}
