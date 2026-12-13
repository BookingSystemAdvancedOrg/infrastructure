# Reader role for the AWS invoices, in the DEV account only (the root
# creates it when var.aws_invoice_reader_trusted_role_arns is non-empty,
# dev.tfvars). The AWS invoices for the whole Organization are received by
# the dev account and the Invoicing API answers only there, so prod's
# finance-rollup assumes this role to list them (see docs/FINANCE.md).
#
# Trust: exactly the roles named (prod's finance-rollup execution role).
# Permission: invoicing:ListInvoiceSummaries and nothing else; the API has
# no resource-level scoping (Resource "*" by AWS design). Never an OIDC or
# deploy role.

locals {
  prefix = var.environment == "prod" ? "" : "${var.environment}-"
}

resource "aws_iam_role" "this" {
  name = "${local.prefix}aws-invoice-reader"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = var.trusted_role_arns }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy" "invoices" {
  name = "list-invoice-summaries"
  role = aws_iam_role.this.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListInvoiceSummaries"
        Effect   = "Allow"
        Action   = "invoicing:ListInvoiceSummaries"
        Resource = "*"
      }
    ]
  })
}
