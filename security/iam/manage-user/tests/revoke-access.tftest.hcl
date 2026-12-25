# manage-user may note revoked users on a restaurant's rows, nothing else in the
# tenant table. Mocked AWS, nothing created:
#   terraform -chdir=security/iam/manage-user init -backend=false && terraform -chdir=security/iam/manage-user test

mock_provider "aws" {}

variables {
  environment               = "dev"
  region                    = "eu-north-1"
  user_table_arn            = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-user"
  user_pool_arn             = "arn:aws:cognito-idp:eu-north-1:123456789012:userpool/test"
  user_backdrops_bucket_arn = "arn:aws:s3:::dev-user-backdrops"
  user_backdrops_table_arn  = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-user-backdrops"
  tenant_table_arn          = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-tenant"
}

run "only_updates_on_restaurant_rows" {
  assert {
    condition = jsondecode(aws_iam_role_policy.revoke_access.policy).Statement == [{
      Sid      = "NoteRevokedUsers"
      Effect   = "Allow"
      Action   = "dynamodb:UpdateItem"
      Resource = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-tenant"
      Condition = {
        "ForAllValues:StringLike" = { "dynamodb:LeadingKeys" = ["TENANT#*"] }
      }
    }]
    error_message = "UpdateItem only, on TENANT# rows of the tenant table only"
  }
}
