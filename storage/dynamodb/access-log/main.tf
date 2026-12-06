# Booqy support access log (application/docs/SUPER-ACCESS.md 5): one row per
# request a Booqy super user makes in a restaurant's admin, allowed or
# refused. Append-only for the Lambdas (PutItem), read by tenant-account (the
# owner) and platform-tenants (Booqy Console).
#
#   PK TENANT#<tenantId>   SK <iso time>#<random>
#
# Rows expire after 24 months (ttl). The name is the tenant table's plus
# "-access-log": the application derives it from TENANT_TABLE_NAME, which
# every function that serves a restaurant already has.
resource "aws_dynamodb_table" "this" {
  name         = "${var.tenant_table_name}-access-log"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PK"
  range_key    = "SK"

  attribute {
    name = "PK"
    type = "S"
  }

  attribute {
    name = "SK"
    type = "S"
  }

  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }

  deletion_protection_enabled = var.environment == "prod"

  tags = {
    Environment = var.environment
  }
}
