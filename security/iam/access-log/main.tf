# Access to the Booqy support access log (storage/dynamodb/access-log), that
# table only. Readers get a managed policy (platform-tenants' inline policies
# are near IAM's per-role size limit); writers a small inline one (several of
# those roles are near the managed-policies-per-role limit). Nobody updates or
# deletes rows.
resource "aws_iam_policy" "read" {
  name        = var.environment == "prod" ? "access-log-read" : "${var.environment}-access-log-read"
  description = "Query the Booqy support access log by restaurant"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "ReadSupportAccessLog"
      Effect   = "Allow"
      Action   = "dynamodb:Query"
      Resource = "${var.access_log_table_arn}"
    }]
  })

  tags = {
    Environment = var.environment
  }
}

resource "aws_iam_role_policy_attachment" "read" {
  for_each = var.reader_role_names

  role       = each.value
  policy_arn = aws_iam_policy.read.arn
}

resource "aws_iam_role_policy" "write" {
  for_each = var.writer_role_names

  name = "support-access-log-write"
  role = each.value

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "RecordSupportAccess"
      Effect   = "Allow"
      Action   = "dynamodb:PutItem"
      Resource = "${var.access_log_table_arn}"
    }]
  })
}
