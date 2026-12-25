# A guest's erasure strips the offer documents in the catering history, so
# guest-privacy needs UpdateItem there, and nothing wider (no put, no delete).
# This checks the role only. The table's resource policy still denies the call,
# see storage/dynamodb/catering-request-history/tests/append-only.tftest.hcl.
# Mocked AWS, plan only (no AWS account, nothing created):
#   terraform -chdir=security/iam/guest-privacy init -backend=false && terraform -chdir=security/iam/guest-privacy test

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

variables {
  environment         = "dev"
  region              = "eu-north-1"
  tenant_table_arn    = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-tenant"
  consent_table_arn   = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-consent-log"
  marketing_table_arn = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-marketing"
  location_table_arn  = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-location"
  guest_table_arns = [
    "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-reservation",
    "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-order",
    "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-catering-requests",
  ]
  catering_history_table_arn    = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-catering-request-history"
  catering_documents_bucket_arn = "arn:aws:s3:::dev-catering-documents"
  stripe_secret_arn             = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:dev/platform/stripe"
}

run "erasure_may_update_the_catering_history" {
  command = plan

  assert {
    condition = [
      for s in jsondecode(aws_iam_role_policy.data.policy).Statement : s.Action
      if contains(flatten([s.Resource]), var.catering_history_table_arn)
    ] == [["dynamodb:Query", "dynamodb:UpdateItem"]]
    error_message = "guest-privacy must have exactly Query and UpdateItem on the catering history table"
  }
}

run "erasure_may_read_the_platform_stripe_key_and_no_other_secret" {
  command = plan

  assert {
    condition = jsondecode(aws_iam_role_policy.stripe_secret.policy).Statement == [{
      Sid      = "ReadPlatformStripeKey"
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = var.stripe_secret_arn
    }]
    error_message = "guest-privacy must read exactly the platform Stripe secret"
  }
}
