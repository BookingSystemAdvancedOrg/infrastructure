# dish-margin (feature J): no resources yet, locals only.
locals {
  prefix = var.environment == "prod" ? "" : "${var.environment}-"
  name   = "${local.prefix}dish-margin"
}
