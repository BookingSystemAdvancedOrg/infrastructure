# Execution role for the NotificationFn Lambda.
#
# Invoked off the reservation table's DynamoDB Stream (see
# notify_on_reservation_status_change in storage/dynamodb/reservation) to
# text and, for failed-charge statuses, email the customer.
#
# Scoped to exactly the four stream-read actions the event source mapping's
# polling needs - not dynamodb:*: this Lambda only reacts to records the
# stream hands it and never reads the live table. Its one item right there is
# writing short links (short_links below).

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "notification" : "${var.environment}-notification"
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

resource "aws_iam_role_policy" "dynamodb_stream_read" {
  name = "reservation-stream-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadReservationStream"
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams",
        ]
        Resource = "${var.reservation_stream_arn}"
      }
    ]
  })
}

# The short manage link in a booking SMS (GET /k/{code}) is a LINK#<code> row
# in the reservation table. LINK# rows only: this role can never write a
# booking.
resource "aws_iam_role_policy" "short_links" {
  name = "reservation-short-links"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteShortLinks"
        Effect   = "Allow"
        Action   = "dynamodb:PutItem"
        Resource = var.reservation_table_arn
        Condition = {
          "ForAllValues:StringLike" = { "dynamodb:LeadingKeys" = ["LINK#*"] }
        }
      }
    ]
  })
}

# Same four stream-read actions, scoped to the order table's stream - the
# order ESM (notify_on_order_payment_outcome in storage/dynamodb/order)
# delivers paid/failed payment outcomes through this same Lambda.
resource "aws_iam_role_policy" "order_stream_read" {
  name = "order-stream-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadOrderStream"
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams",
        ]
        Resource = "${var.order_stream_arn}"
      }
    ]
  })
}

# Same four stream-read actions, scoped to the catering-requests table's
# stream - the catering-requests ESM (notify_on_catering_request_created in
# storage/dynamodb/catering-requests) delivers new-pending-request events
# through this same Lambda, which emails the restaurant owner a link-only
# notification (no offer details in the body - that's deliberate, see the
# catering ticket).
resource "aws_iam_role_policy" "catering_requests_stream_read" {
  name = "catering-requests-stream-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadCateringRequestsStream"
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeStream",
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:ListStreams",
        ]
        Resource = "${var.catering_requests_stream_arn}"
      }
    ]
  })
}

# All three stream mappings (reservation, order, catering-requests) send
# batches they gave up on to the notification-stream DLQ - Lambda writes the
# failure record with this role, so it needs SendMessage on exactly that queue.
resource "aws_iam_role_policy" "stream_dlq" {
  name = "notification-stream-dlq-send"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SendFailedStreamBatchesToDlq"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = "${var.notification_dlq_arn}"
      }
    ]
  })
}

# Catering emails to customers carry their magic link, which is an HMAC
# over the request id - NotificationFn rebuilds it from the stream record
# with this key instead of the raw link ever being stored.
resource "aws_iam_role_policy" "catering_link_signing_key" {
  name = "catering-link-signing-key-read"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadCateringLinkSigningKey"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = "${var.catering_link_signing_key_secret_arn}"
      }
    ]
  })
}

# SNS phone-number publishing (SMS) has no per-number ARN to scope to -
# AWS requires Resource = "*" for direct-to-phone-number sns:Publish calls,
# since an arbitrary customer phone number isn't a resource that exists in
# your account.
resource "aws_iam_role_policy" "sns_publish" {
  name = "sns-publish-sms"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "PublishSmsToCustomer"
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy" "ses_send_email" {
  name = "ses-send-email"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SendEmailFromNoReplyIdentity"
        Effect   = "Allow"
        Action   = ["ses:SendEmail", "ses:SendRawEmail"] # Raw: a booking confirmation carries an .ics
        Resource = "${var.ses_identity_arn}"
      },
      {
        # SES also authorizes against the RECIPIENT's identity when the
        # recipient is itself a verified identity (always the case in the SES
        # sandbox, where only verified addresses can receive). Any identity in
        # this account, but only for mail sent FROM the no-reply address.
        Sid      = "SendToVerifiedRecipientIdentities"
        Effect   = "Allow"
        Action   = ["ses:SendEmail", "ses:SendRawEmail"] # Raw: a booking confirmation carries an .ics
        Resource = "arn:aws:ses:${var.region}:${data.aws_caller_identity.current.account_id}:identity/*"
        Condition = {
          StringLike = {
            "ses:FromAddress" = [var.from_address, "*<${var.from_address}>"]
          }
        }
      }
    ]
  })
}

# Finance: +1 on the restaurant's day row per email and SMS sent, so AWS
# cost can be split by messages. UpdateItem only - this role can neither
# read figures nor touch other rows' fields.
resource "aws_iam_role_policy" "finance_counters" {
  name = "finance-counters"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "CountMessagesSent"
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = var.finance_table_arn
      }
    ]
  })
}

# Dev mail outbox: write-only, and only when the outbox exists
# (var.mail_outbox, never prod). Dev sends through SES and SNS like prod and
# the outbox keeps a copy.
resource "aws_iam_role_policy" "mail_outbox" {
  count = var.mail_outbox_enabled ? 1 : 0
  name  = "mail-outbox-write"
  role  = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteDevMailOutbox"
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = "${var.mail_outbox_bucket_arn}/outbox/*"
      }
    ]
  })
}

# Sent markers: one "sent#<hash>" row per notice on the request-guard table,
# claimed before sending (conditional PutItem) and released (DeleteItem) when
# nothing went out, so a stream retry or DLQ replay never sends twice.
resource "aws_iam_role_policy" "sent_markers" {
  name = "notice-sent-markers"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ClaimNoticeSentMarkers"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:DeleteItem"]
        Resource = var.request_guard_table_arn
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
