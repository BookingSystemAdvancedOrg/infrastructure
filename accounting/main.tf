# Accounting export (Bokföring): the owner's BAS account mapping (stored on
# the location item, attribute `accounting`) and the SIE 4 / CSV export of
# one balanced verifikation per business day. Application side:
# functions/accounting, shared/accounting.py, shared/accounting_export.py,
# docs/ACCOUNTING-EXPORT.md.
#
# Read only on the money: the function only reads orders, reservations
# (card guarantee fees), catering requests and offers and the connected
# account's Stripe balance transactions.
# Its one write is the mapping on the caller's own location item.

data "aws_caller_identity" "current" {}

locals {
  prefix   = var.environment == "prod" ? "" : "${var.environment}-"
  account  = data.aws_caller_identity.current.account_id
  function = "accounting"
  name     = "${local.prefix}${local.function}"
}

resource "aws_iam_role" "fn" {
  name = "${local.name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = {
    Environment = var.environment
  }
}

# Least privilege. Tenant/location reads come from the shared tenant-context
# policy (config.tf tenant_aware_role_names). Query/GetItem only on the
# money tables: no PutItem, UpdateItem or DeleteItem there.
resource "aws_iam_role_policy" "fn" {
  name = "${local.function}-access"
  role = aws_iam_role.fn.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # The mapping only: the update may touch nothing but `accounting`.
        Sid      = "SaveAccountMapping"
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = var.location_table_arn
        Condition = {
          "ForAllValues:StringEquals" = {
            "dynamodb:Attributes" = ["PK", "SK", "accounting"]
          }
          StringEqualsIfExists = {
            "dynamodb:ReturnValues" = ["NONE", "UPDATED_OLD", "UPDATED_NEW"]
          }
        }
      },
      {
        # The tenant's own partition: which locations share a Stripe account
        # (payouts are booked on one of them).
        Sid      = "ListTenantLocations"
        Effect   = "Allow"
        Action   = "dynamodb:Query"
        Resource = var.location_table_arn
      },
      {
        Sid    = "ReadSales"
        Effect = "Allow"
        Action = ["dynamodb:Query", "dynamodb:GetItem"]
        Resource = [
          var.order_table_arn,
          var.reservation_table_arn,
          var.catering_requests_table_arn,
          var.catering_history_table_arn,
        ]
      },
      {
        # The platform Stripe key (Stripe-Account header = the restaurant):
        # balance transactions, read only.
        Sid      = "ReadStripeSecret"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.stripe_secret_arn
      },
    ]
  })
}

resource "aws_iam_role_policy" "logs" {
  name = "cloudwatch-logs"
  role = aws_iam_role.fn.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "WriteLogs"
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "arn:aws:logs:${var.region}:${local.account}:log-group:/aws/lambda/${local.name}:*"
    }]
  })
}

resource "aws_cloudwatch_log_group" "fn" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = 30

  tags = {
    Environment = var.environment
  }
}

resource "aws_lambda_function" "fn" {
  function_name = local.name
  role          = aws_iam_role.fn.arn
  package_type  = "Image"
  image_uri     = "${var.ecr_repository_url}:latest"
  publish       = true
  architectures = ["arm64"]
  # A year's export reads a few hundred DynamoDB pages and Stripe's list.
  # API Gateway stops at 30 s.
  timeout     = 29
  memory_size = 1024

  # The application pipeline releases <repo>:<sha>; Terraform sets only the first image.
  lifecycle {
    ignore_changes = [image_uri]
  }

  environment {
    variables = {
      ENVIRONMENT                         = var.environment
      TENANT_TABLE_NAME                   = var.tenant_table_name
      LOCATION_TABLE_NAME                 = var.location_table_name
      LOCATION_ID_INDEX_NAME              = var.location_id_index_name
      USER_TABLE_NAME                     = var.user_table_name
      ORDER_TABLE_NAME                    = var.order_table_name
      RESERVATION_TABLE_NAME              = var.reservation_table_name
      CATERING_REQUESTS_TABLE_NAME        = var.catering_requests_table_name
      CATERING_REQUEST_HISTORY_TABLE_NAME = var.catering_history_table_name
      STRIPE_SECRET_ARN                   = var.stripe_secret_arn
      STRIPE_API_VERSION                  = var.stripe_api_version
    }
  }

  depends_on = [aws_cloudwatch_log_group.fn, aws_iam_role_policy.logs]

  tags = {
    Environment = var.environment
  }
}

# Callers invoke "live"; CodeDeploy moves it (orchestration/lambda-releases).
resource "aws_lambda_alias" "live" {
  name             = "live"
  function_name    = aws_lambda_function.fn.function_name
  function_version = aws_lambda_function.fn.version

  lifecycle {
    ignore_changes = [function_version, routing_config]
  }
}

resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name        = "${local.name}-errors"
  alarm_description = "accounting crashed, timed out or ran out of memory (Lambda errors) during an account mapping save or a SIE/CSV export. Check the accounting logs; nothing is written but the mapping."
  namespace         = "AWS/Lambda"
  metric_name       = "Errors"
  dimensions        = { FunctionName = aws_lambda_function.fn.function_name }

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }
}

# A bug in the handler is answered with a 500, so Lambda Errors stays 0. It logs
# "accounting failed" (text log format: a quoted phrase). Not "accounting
# unavailable" or the Stripe lines: those are 502/503 answers a retry solves.
resource "aws_cloudwatch_log_metric_filter" "failed" {
  name           = "${local.name}-failed"
  log_group_name = aws_cloudwatch_log_group.fn.name
  pattern        = "\"accounting failed\""

  metric_transformation {
    name          = "AccountingFailed"
    namespace     = "Booqy/${var.environment}"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "failed" {
  alarm_name        = "${local.name}-failed"
  alarm_description = "An account mapping save or a SIE/CSV export hit an unexpected error (a bug) and the restaurant got a 500. Search the accounting logs for 'accounting failed': the stack trace is there."
  namespace         = "Booqy/${var.environment}"
  metric_name       = "AccountingFailed"

  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = {
    Environment = var.environment
  }

  depends_on = [aws_cloudwatch_log_metric_filter.failed]
}
