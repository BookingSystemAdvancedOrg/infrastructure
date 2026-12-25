# Execution role for the PlatformTenantsFn Lambda - the /platform/* API the
# operator console (Booqy Console repo, which also holds this Lambda's code) calls (operator pool token + platform/admin scope,
# enforced by API Gateway before this Lambda runs).
#
# Owns the tenant table (create/update tenants, plans, domains rows) and
# starts the provisioning workflows instead of provisioning anything itself:
# onboarding, domain attach/detach and offboarding are Step Functions state
# machines (orchestration/tenant-workflows), so this role can start them but
# holds none of their Cognito/CloudFront/Stripe-account permissions.
#
# Cognito actions are for suspend/resume (disable/enable + global sign-out
# of every user of the tenant) and for inviting additional owners.

data "aws_caller_identity" "current" {}

locals {
  function_name = var.environment == "prod" ? "platform-tenants" : "${var.environment}-platform-tenants"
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

resource "aws_iam_role_policy" "tenant_table" {
  name = "tenant-table-write"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Item-level only - no table-level actions (DeleteTable, UpdateTable,
        # PITR) for an application role, and no Scan.
        Sid    = "ItemAccessTenantTable"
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
        Resource = [
          "${var.tenant_table_arn}",
          "${var.tenant_table_arn}/index/*",
        ]
      }
    ]
  })
}

# Operators manage a tenant's locations from Booqy Console (a customer opening
# another restaurant): item-level writes only, always under TENANT#<id> keys.
resource "aws_iam_role_policy" "location_table" {
  name = "location-table"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadLocationTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:Query",
        ]
        Resource = [
          "${var.location_table_arn}",
          "${var.location_table_arn}/index/*",
        ]
      },
      {
        Sid    = "ManageTenantLocations"
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
        ]
        Resource = "${var.location_table_arn}"
      }
    ]
  })
}

# Read (list a tenant's users via byTenant for suspend/resume and the tenant
# detail page) + PutItem for the profile row of an additional owner invited
# from the console (POST .../users with role owner). Every other change to an
# account goes through manage-user (users_tab below). The first owner's
# profile is written by the onboarding workflow.
resource "aws_iam_role_policy" "user_table" {
  name = "user-table"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadUserTable"
        Effect = "Allow"
        Action = [
          "dynamodb:Scan",
          "dynamodb:GetItem",
          "dynamodb:Query",
        ]
        Resource = [
          "${var.user_table_arn}",
          "${var.user_table_arn}/index/*",
        ]
      },
      {
        Sid    = "CreateOwnerProfile"
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
        ]
        Resource = "${var.user_table_arn}"
      }
    ]
  })
}

resource "aws_iam_role_policy" "cognito" {
  name = "tenant-user-pool-admin"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Invite an owner and resend any invite (AdminCreateUser), sign a
        # disabled or removed account out; suspend, resume and offboard.
        # Editing and removing accounts goes through manage-user (users_tab).
        # AdminSetUserMFAPreference turns two-step login off for someone who
        # lost the phone (Users tab, "Reset two-step login").
        Sid    = "ManageTenantUsers"
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminGetUser",
          "cognito-idp:AdminDisableUser",
          "cognito-idp:AdminEnableUser",
          "cognito-idp:AdminUserGlobalSignOut",
          "cognito-idp:AdminSetUserMFAPreference",
        ]
        Resource = "${var.tenant_user_pool_arn}"
      },
      {
        # Operators manage each other from Booqy Console (Operators page).
        Sid    = "ManageOperators"
        Effect = "Allow"
        Action = [
          "cognito-idp:ListUsersInGroup",
          "cognito-idp:AdminGetUser",
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminUpdateUserAttributes",
          "cognito-idp:AdminDisableUser",
          "cognito-idp:AdminEnableUser",
          "cognito-idp:AdminUserGlobalSignOut",
          "cognito-idp:AdminDeleteUser",
        ]
        Resource = "${var.operator_user_pool_arn}"
      }
    ]
  })
}

resource "aws_iam_role_policy" "start_workflows" {
  name = "tenant-workflows-start"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "StartTenantWorkflows"
        Effect = "Allow"
        Action = [
          "states:StartExecution",
        ]
        Resource = [
          "${var.onboarding_state_machine_arn}",
          "${var.domain_attach_state_machine_arn}",
          "${var.domain_detach_state_machine_arn}",
          "${var.offboarding_state_machine_arn}",
          "${var.domain_provision_state_machine_arn}",
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy" "describe_workflows" {
  name = "tenant-workflows-describe"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadTenantWorkflowStatus"
        Effect = "Allow"
        Action = [
          "states:DescribeExecution",
        ]
        Resource = [
          "${replace(var.onboarding_state_machine_arn, ":stateMachine:", ":execution:")}:*",
          "${replace(var.domain_attach_state_machine_arn, ":stateMachine:", ":execution:")}:*",
          "${replace(var.domain_detach_state_machine_arn, ":stateMachine:", ":execution:")}:*",
          "${replace(var.offboarding_state_machine_arn, ":stateMachine:", ":execution:")}:*",
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy" "stripe_secret" {
  name = "platform-stripe-secret"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadPlatformStripeKey"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
        ]
        Resource = "${var.stripe_secret_arn}"
      }
    ]
  })
}

# AWS cost report to Google Drive: the OAuth client (set by hand) is read, and
# the refresh token is written back on Connect and removed on Disconnect. This
# one secret only. The report itself needs nothing new: the finance table,
# the tenant table and the alert topic are already granted above and below.
resource "aws_iam_role_policy" "cost_report_drive" {
  name = "cost-report-drive-secret"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CostReportDriveSecret"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
        ]
        Resource = var.cost_report_drive_secret_arn
      }
    ]
  })
}

# Dev mail outbox (Booqy Console "Mail outbox"): list and read outbox/* for
# GET /platform/outbox, and PutObject on outbox/* for the mail the console
# itself sends there (booqy-console api mail.py, news). Only when the outbox
# exists (var.mail_outbox, never prod; refused here too).
resource "aws_iam_role_policy" "mail_outbox" {
  count = var.mail_outbox_enabled && var.environment != "prod" ? 1 : 0
  name  = "mail-outbox-read"
  role  = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListDevMailOutbox"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = var.mail_outbox_bucket_arn
        Condition = {
          StringLike = { "s3:prefix" = ["outbox/*"] }
        }
      },
      {
        Sid      = "ReadDevMailOutbox"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${var.mail_outbox_bucket_arn}/outbox/*"
      }
    ]
  })
}

# Domains the platform runs DNS for (Booqy Console "Add domain": buy a new
# domain, or connect one by switching its name servers - and later move a
# connected domain's registration into Route 53). Only with restaurant
# domains on. Route 53 Domains has no resource-level permissions - who may
# buy is decided by the operator pool + platform_admin group in front of
# this Lambda. Record changes are allowed in any hosted zone EXCEPT the
# platform's own (booqy.se / dev.booqy.se, and in dev test. and test-dev.),
# which only Terraform changes. RegisterDomain and TransferDomain: prod only.
resource "aws_iam_role_policy" "domains" {
  count = var.domains_enabled ? 1 : 0
  name  = "restaurant-domains"
  role  = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid    = "SearchRegisterAndTransferDomains"
        Effect = "Allow"
        # Buying and transferring only in prod (owner 2026-11-15): the dev
        # console maps a test customer's domain onto the test zones instead,
        # and the API refuses outside prod too.
        Action = concat([
          "route53domains:CheckDomainAvailability",
          "route53domains:GetDomainSuggestions",
          "route53domains:ListPrices",
          ], var.environment == "prod" ? ["route53domains:RegisterDomain"] : [], [
          "route53domains:CheckDomainTransferability",
          ], var.environment == "prod" ? ["route53domains:TransferDomain"] : [], [
          "route53domains:GetOperationDetail",
        ])
        Resource = "*"
      },
      {
        Sid    = "CreateAndFindZones"
        Effect = "Allow"
        Action = [
          "route53:CreateHostedZone",
          "route53:ListHostedZonesByName",
        ]
        Resource = "*"
      },
      {
        Sid    = "ManageRestaurantZones"
        Effect = "Allow"
        Action = [
          "route53:GetHostedZone",
          "route53:ListResourceRecordSets",
          "route53:ChangeResourceRecordSets",
          "route53:ChangeTagsForResource",
          "route53:GetChange",
        ]
        Resource = [
          "arn:aws:route53:::hostedzone/*",
          "arn:aws:route53:::change/*",
        ]
      },
      {
        Sid    = "RegistreringsbevisUploads"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject",
        ]
        Resource = "${var.domain_documents_bucket_arn}/tenants/*"
      },
      {
        # Each operator's image library (console/<sub>/...): PutObject signs
        # the presigned POST and writes thumbnails, GetObject the presigned
        # GETs, HeadObject and the thumbnail read, DeleteObject removes.
        Sid    = "OperatorBackdropImages"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject",
        ]
        Resource = "${var.user_backdrops_bucket_arn}/console/*"
      },
      {
        # Operator deletion: every object under console/<sub>/.
        Sid      = "ListOperatorBackdrops"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = var.user_backdrops_bucket_arn
        Condition = {
          StringLike = { "s3:prefix" = ["console/*"] }
        }
      },
      {
        Sid      = "OperatorBackdropLibrary"
        Effect   = "Allow"
        Action   = ["dynamodb:Query", "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem"]
        Resource = var.user_backdrops_table_arn
      }
      ], [for statement in [
        {
          # Own domains (owner 2026-11-15), prod only (dev simulates and
          # never calls Route 53 Domains for these): the transfer-in reminders
          # (the owner's approval e-mail sent again), the daily health check
          # (expiry, renewals, failed operations, unconfirmed registrant
          # e-mail) and the transfer-out code a leaving customer gets for a
          # domain Booqy registered or moved in for them.
          Sid    = "OwnDomainsLifecycle"
          Effect = "Allow"
          Action = [
            "route53domains:GetDomainDetail",
            "route53domains:ListDomains",
            "route53domains:ListOperations",
            "route53domains:GetContactReachabilityStatus",
            "route53domains:ResendOperationAuthorization",
            "route53domains:RetrieveDomainAuthCode",
          ]
          Resource = "*"
        },
        {
          # The daily health check's metrics, in its own namespace only.
          Sid      = "OwnDomainsMetrics"
          Effect   = "Allow"
          Action   = "cloudwatch:PutMetricData"
          Resource = "*"
          Condition = {
            StringEquals = { "cloudwatch:namespace" = "Booqy/Domains" }
          }
        }
      ] : statement if var.environment == "prod"], var.site_redirect_kvs_arn == "" ? [] : [
      {
        # The restaurant sites' 301s (network/platform-domain/redirects.tf):
        # this store only.
        Sid    = "SiteRedirects"
        Effect = "Allow"
        Action = [
          "cloudfront-keyvaluestore:DescribeKeyValueStore",
          "cloudfront-keyvaluestore:GetKey",
          "cloudfront-keyvaluestore:PutKey",
          "cloudfront-keyvaluestore:DeleteKey",
        ]
        Resource = var.site_redirect_kvs_arn
      }
      ], var.platform_zone_id == "" ? [] : [
      {
        Sid    = "NeverThePlatformZone"
        Effect = "Deny"
        Action = [
          "route53:ChangeResourceRecordSets",
          "route53:ChangeTagsForResource",
          "route53:DeleteHostedZone",
        ]
        # Dev: also the test sites zones (test.<domain>, test-dev.<domain>).
        # (prod keeps its single-ARN statement exactly as it was).
        Resource = jsondecode(length(var.extra_protected_zone_ids) == 0 ? jsonencode("arn:aws:route53:::hostedzone/${var.platform_zone_id}") : jsonencode([
          for id in concat([var.platform_zone_id], var.extra_protected_zone_ids) : "arn:aws:route53:::hostedzone/${id}"
        ]))
      }
    ])
  })
}

# Scoped to exactly this function's own log group - not logs:* on everything.
# No logs:CreateLogGroup: the log group is provisioned explicitly alongside
# the function (compute/lambda/<name>) with a real retention period.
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

# News to the restaurant owners (Booqy Console, Mail page): sent from the
# platform's no-reply address, replies go to support. Same shape as the
# notification and demo-request roles; SendRawEmail because the logo travels
# as an inline image (multipart/related).
resource "aws_iam_role_policy" "ses" {
  name = "ses-send-news"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SendFromNoReplyIdentity"
        Effect   = "Allow"
        Action   = ["ses:SendEmail", "ses:SendRawEmail"]
        Resource = var.ses_identity_arn
      },
      {
        # SES also authorizes against the RECIPIENT's identity when it is a
        # verified identity (the sandbox) - any identity in this account,
        # but only for mail from the no-reply address.
        Sid      = "SendToVerifiedRecipientIdentities"
        Effect   = "Allow"
        Action   = ["ses:SendEmail", "ses:SendRawEmail"]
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

# A send to every owner is longer than one API call: the function writes the
# newsletter row and invokes itself asynchronously (and again before its own
# timeout) - only its own function, through the live alias.
resource "aws_iam_role_policy" "self_invoke" {
  name = "invoke-self"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "InvokeOwnFunction"
        Effect = "Allow"
        Action = "lambda:InvokeFunction"
        Resource = [
          "arn:aws:lambda:${var.region}:${data.aws_caller_identity.current.account_id}:function:${local.function_name}",
          "arn:aws:lambda:${var.region}:${data.aws_caller_identity.current.account_id}:function:${local.function_name}:*",
        ]
      }
    ]
  })
}

# Finance: the Finance page reads the per-day figures and the invoice ledger,
# starting a subscription writes the Stripe customer lookup (tenant table,
# already covered above) and importing invoices from Stripe writes ledger
# rows. Rebuild hands a date range to finance-rollup; the dunning task
# emails the operators when it suspends or resumes a customer.
resource "aws_iam_role_policy" "finance" {
  name = "finance"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "FinanceTable"
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:Query",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:BatchWriteItem",
        ]
        Resource = var.finance_table_arn
      },
      {
        Sid    = "RebuildFigures"
        Effect = "Allow"
        Action = "lambda:InvokeFunction"
        Resource = [
          var.finance_rollup_lambda_arn,
          "${var.finance_rollup_lambda_arn}:*",
        ]
      },
      {
        Sid      = "NotifyOperators"
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = var.alert_topic_arn
      },
    ]
  })
}

# Website tab: status, Retry, Ge åtkomst, Redeploy and Archive of the
# restaurant's site repo all go through the site-repo function (it holds
# the GitHub App key; this role never sees it).
resource "aws_iam_role_policy" "site_repo" {
  name = "site-repo"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "WebsiteRepoActions"
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = var.site_repo_function_arn
    }]
  })
}

# Locations tab: each location's printer setup (Print table, PK
# LOCATION#<locationId>; the API checks the location belongs to the tenant
# in the path first). Item-level only, the table itself, no index, no Scan:
# status (printers, last seen, "Inga skrivare än"), add a printer (its
# secret is shown once), rename, test print and remove.
resource "aws_iam_role_policy" "print_table" {
  name = "print-table"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "LocationPrinters"
      Effect = "Allow"
      Action = [
        "dynamodb:GetItem",
        "dynamodb:BatchGetItem",
        "dynamodb:Query",
        "dynamodb:PutItem",
        "dynamodb:UpdateItem",
        "dynamodb:DeleteItem",
      ]
      Resource = var.print_table_arn
    }]
  })
}

# Users tab: every sign-in account of a customer (owners and staff) is
# changed with the admin app's own rules: manage-user (invite staff, edit,
# role, disable, enable, remove) and tenant-account (a staff user's
# permissions only). Both accept a direct invoke from this role as an owner of
# the restaurant named in the call (application shared/console_invoke.py).
resource "aws_iam_role_policy" "users_tab" {
  name = "users-tab"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "TenantUserFunctions"
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = [var.manage_user_function_arn, var.tenant_account_function_arn]
    }]
  })
}

# Dev twins (dev only, docs/DEV-TWINS.md): the twin seeder sets up a twin's
# Kom igång and guest features (catering, gift cards, waitlist, events)
# through the admin's own functions, invoked directly as an owner of that
# twin (application shared/console_invoke.py; those functions accept such a
# call only outside prod). Never granted in prod.
#
# A managed policy, not inline: this role's inline policies together must
# stay under IAM's 10,240-character limit per role, and with the mail outbox
# and 16 alias ARNs here dev came within a few dozen characters of it.
# tests/limits.tftest.hcl checks the inline total and that prod gets none of
# this; run it before adding an inline policy to this role (command in it).
resource "aws_iam_policy" "dev_twins" {
  count       = var.environment != "prod" && length(var.dev_twin_function_arns) > 0 ? 1 : 0
  name        = "${local.function_name}-dev-twins"
  description = "Dev only: the dev twin seeder invokes the tenant functions' live aliases as the twin's owner"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "DevTwinSeed"
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = var.dev_twin_function_arns
    }]
  })

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy_attachment" "dev_twins" {
  count      = length(aws_iam_policy.dev_twins)
  role       = aws_iam_role.this.name
  policy_arn = aws_iam_policy.dev_twins[0].arn
}

# Prod only: the AWS invoices are in the management account; this role may
# assume exactly its read-only booqy-invoice-reader (list invoices, read
# their PDFs) to save each invoice PDF to Google Drive. Dev never uploads.
resource "aws_iam_role_policy" "aws_invoice_pdfs" {
  count = var.aws_invoice_role_arn == "" ? 0 : 1
  name  = "aws-invoice-pdfs"
  role  = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "AssumeInvoiceReader"
      Effect   = "Allow"
      Action   = "sts:AssumeRole"
      Resource = var.aws_invoice_role_arn
    }]
  })
}
