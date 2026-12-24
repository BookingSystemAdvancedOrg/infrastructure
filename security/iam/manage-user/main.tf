# Execution role for the manage-user Lambda.
#
# User table: only the item-level actions the function's code calls (application repo:
# functions/<name>/app.py and the shared modules it imports) - no table-
# level actions (DeleteTable, UpdateTable, backups, TTL...). Add an action
# here when the code starts calling a new one.
#
# Cognito access is scoped to the specific Admin* actions "manage-user"
# actually needs to run the full staff lifecycle - inviting (AdminCreateUser
# + AdminAddUserToGroup to assign staff_user/owner_user within the caller's own tenant - new users get custom:tenant_id = the caller's tenant_id claim), updating,
# deactivating/reactivating, and removing someone - rather than a blanket
# cognito-idp:* wildcard, which would also grant things like deleting the
# user pool itself.

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "manage-user" : "${var.environment}-manage-user"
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

resource "aws_iam_role_policy" "dynamodb_full" {
  name = "user-table-full-access"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ItemAccessUserTable"
        Effect = "Allow"
        Action = [
          "dynamodb:DeleteItem",
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query",
          "dynamodb:UpdateItem", # the guide: guideCompletedAt on the caller's own row
        ]
        Resource = "${var.user_table_arn}"
      },
      {
        # List a tenant's users (Query byTenant) - never a Scan.
        Sid      = "ListUsersByTenant"
        Effect   = "Allow"
        Action   = "dynamodb:Query"
        Resource = "${var.user_table_arn}/index/byTenant"
      }
    ]
  })
}

# A deactivated, deleted or moved user loses access at once: manage-user notes
# them in revokedSubs on the restaurant's PROFILE row, which every function
# reads with the tenant (application shared/tenant.py). TENANT# rows only: never
# the plan catalogue, slugs, domains or Stripe lookups.
resource "aws_iam_role_policy" "revoke_access" {
  name = "tenant-revoked-users"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "NoteRevokedUsers"
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = var.tenant_table_arn
        Condition = {
          "ForAllValues:StringLike" = { "dynamodb:LeadingKeys" = ["TENANT#*"] }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "cognito_user_management" {
  name = "cognito-user-management"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageStaffLifecycleInUserPool"
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminDeleteUser",
          "cognito-idp:AdminDisableUser",
          "cognito-idp:AdminEnableUser",
          "cognito-idp:AdminUpdateUserAttributes",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminRemoveUserFromGroup",
          "cognito-idp:AdminGetUser",
          "cognito-idp:AdminListGroupsForUser",
        ]
        Resource = "${var.user_pool_arn}"
      }
    ]
  })
}

# Deleting a user also deletes their background image library and profile
# picture (user-backdrop): every object under admin/<tenantId>/<sub>/ and
# the user's items in the user-backdrops table. The user list shows each
# user's picture (presigned GET of .../avatar.webp); owners may delete a
# staff member's picture (DELETE /users/{sub}/avatar).
resource "aws_iam_role_policy" "user_backdrops" {
  name = "user-backdrop-delete"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListUserBackdrops"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = var.user_backdrops_bucket_arn
        Condition = {
          StringLike = { "s3:prefix" = ["admin/*"] }
        }
      },
      {
        Sid      = "DeleteUserBackdrop"
        Effect   = "Allow"
        Action   = "s3:DeleteObject"
        Resource = "${var.user_backdrops_bucket_arn}/admin/*"
      },
      {
        # Staff profile pictures: HeadObject and the presigned GET links on
        # GET /list-users and GET /users/{sub} (admin/<tenantId>/<sub>/avatar.webp only).
        Sid      = "ReadUserAvatars"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${var.user_backdrops_bucket_arn}/admin/*/avatar.webp"
      },
      {
        Sid      = "DeleteUserBackdropItems"
        Effect   = "Allow"
        Action   = ["dynamodb:Query", "dynamodb:DeleteItem", "dynamodb:BatchWriteItem"]
        Resource = var.user_backdrops_table_arn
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
