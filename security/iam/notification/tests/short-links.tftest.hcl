# notification may write short links in the reservation table, never a booking.
# Mocked AWS, nothing created:
#   terraform -chdir=security/iam/notification init -backend=false && terraform -chdir=security/iam/notification test

mock_provider "aws" {}

variables {
  environment                          = "dev"
  region                               = "eu-north-1"
  reservation_table_arn                = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-reservation"
  reservation_stream_arn               = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-reservation/stream/1"
  order_stream_arn                     = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-order/stream/1"
  catering_requests_stream_arn         = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-catering-requests/stream/1"
  ses_identity_arn                     = "arn:aws:ses:eu-north-1:123456789012:identity/example.se"
  from_address                         = "noreply@example.se"
  notification_dlq_arn                 = "arn:aws:sqs:eu-north-1:123456789012:dev-notification-stream-dlq"
  catering_link_signing_key_secret_arn = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:a"
  finance_table_arn                    = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-finance"
  request_guard_table_arn              = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-request-guard"
}

run "short_link_rows_only" {
  assert {
    condition = jsondecode(aws_iam_role_policy.short_links.policy).Statement == [{
      Sid      = "WriteShortLinks"
      Effect   = "Allow"
      Action   = "dynamodb:PutItem"
      Resource = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-reservation"
      Condition = {
        "ForAllValues:StringLike" = { "dynamodb:LeadingKeys" = ["LINK#*"] }
      }
    }]
    error_message = "PutItem only, on LINK# rows only: never a booking row"
  }
}
