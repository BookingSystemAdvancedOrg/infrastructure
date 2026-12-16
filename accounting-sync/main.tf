# accounting-sync (feature I): no resources yet, locals only.
locals {
  prefix = var.environment == "prod" ? "" : "${var.environment}-"
  name   = "${local.prefix}accounting-sync"
}
