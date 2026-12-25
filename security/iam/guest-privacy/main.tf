# Execution role for the guest-privacy Lambda (application
# functions/guest-privacy): the owner's privacy notice, consent
# withdrawals on a guest's behalf, and a guest's export and erasure. The tenant-context read policy is
# attached in the root privacy-consent.tf.

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "guest-privacy" : "${var.environment}-guest-privacy"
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

resource "aws_iam_role_policy" "data" {
  name = "guest-privacy-data"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # privacyNotice on the caller's own PROFILE row (the handler only
        # ever uses the tenant_id from the token).
        Sid      = "PrivacyNotice"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
        Resource = var.tenant_table_arn
      },
      {
        # Append-only for consent changes: Query and PutItem, never
        # UpdateItem. DeleteItem is for erasure only (consent.suppress_now
        # leaves a bare suppression record).
        Sid      = "ConsentLog"
        Effect   = "Allow"
        Action   = ["dynamodb:Query", "dynamodb:PutItem", "dynamodb:DeleteItem"]
        Resource = var.consent_table_arn
      },
      {
        # The subscriber list follows a withdrawal (status unsubscribed); an
        # erasure deletes the subscriber and welcome-offer rows, the export
        # reads them.
        Sid      = "SubscriberRows"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query"]
        Resource = var.marketing_table_arn
      },
      {
        # Export and erasure: the restaurant's own locations (PK TENANT#<t>).
        Sid      = "ListOwnLocations"
        Effect   = "Allow"
        Action   = "dynamodb:Query"
        Resource = var.location_table_arn
      },
      {
        # Export and erasure: one guest's bookings, orders and catering
        # requests per location (Query LOCATION#<l>); erasure anonymises
        # them with UpdateItem (receipt and invoice fields stay). No delete.
        Sid      = "GuestRows"
        Effect   = "Allow"
        Action   = ["dynamodb:Query", "dynamodb:UpdateItem"]
        Resource = var.guest_table_arns
      },
      {
        # Export: the guest's own catering events (request, signing).
        # UpdateItem is for erasure to strip the guest's name, e-mail and
        # address from the offer documents (OFFER#), but it has NO EFFECT
        # yet: the table's resource policy denies UpdateItem to everyone
        # (storage/dynamodb/catering-request-history, DenyHistoryMutation),
        # so those fields stay until that policy exempts this role.
        Sid      = "CateringHistoryRows"
        Effect   = "Allow"
        Action   = ["dynamodb:Query", "dynamodb:UpdateItem"]
        Resource = var.catering_history_table_arn
      },
    ]
  })
}

# Erasure deletes a guest's unlocked catering offer files, every version
# (application functions/guest-privacy _delete_offer_files). Only offers/:
# signed/ and invoices/ are never listed or deleted here, and no
# s3:BypassGovernanceRetention, so a locked version stays until its lock ends.
resource "aws_iam_role_policy" "offer_files" {
  name = "guest-privacy-offer-files"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListOfferFileVersions"
        Effect   = "Allow"
        Action   = "s3:ListBucketVersions"
        Resource = var.catering_documents_bucket_arn
        Condition = {
          StringLike = { "s3:prefix" = "*/offers/*" }
        }
      },
      {
        # GetObjectRetention: tells a locked file (stays, is counted) from a real refusal.
        Sid      = "DeleteOfferFileVersions"
        Effect   = "Allow"
        Action   = ["s3:DeleteObjectVersion", "s3:GetObjectRetention"]
        Resource = "${var.catering_documents_bucket_arn}/*/offers/*"
      },
    ]
  })
}

# Platform Stripe key: an erasure deletes the Stripe Customer a card guarantee
# made on the restaurant's connected account (name, e-mail, phone, card).
resource "aws_iam_role_policy" "stripe_secret" {
  name = "platform-stripe-secret"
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

resource "aws_iam_role_policy" "logs" {
  name = "cloudwatch-logs"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteOwnLogGroup"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.function_name}:*"
      }
    ]
  })
}
