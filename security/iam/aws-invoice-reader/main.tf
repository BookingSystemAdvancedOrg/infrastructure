# Optional reader role for the AWS invoices in this account (the root
# creates it only when var.aws_invoice_reader_trusted_role_arns is
# non-empty). Unused: both environments list the invoices through the
# management account's booqy-invoice-reader role, defined in the
# aws-accounts repo (see docs/FINANCE.md).
#
# Trust: exactly the roles named.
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
