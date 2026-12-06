# Platform-wide secrets - one per environment, shared by every tenant.
#
# The Stripe key here belongs to YOUR platform Stripe account. Restaurants
# are Stripe Connect accounts under it: every Lambda calls Stripe with this
# key plus the tenant's connected account id (Stripe-Account header), so no
# restaurant's own key is ever stored anywhere. That also makes this the
# single most sensitive secret in the stack - it can act on every connected
# account - which is why it lives only here (readable by the specific roles
# granted GetSecretValue on it) and never in a Lambda environment variable.
#
# Seeded with the pipeline's key so the first deploy works; replace it with
# a RESTRICTED key (docs/PLATFORM-SETUP.md lists the permissions) - Terraform
# won't overwrite the rotated value.

locals {
  prefix                  = var.environment == "prod" ? "" : "${var.environment}-"
  recovery_window_in_days = var.environment == "prod" ? 30 : 7
}

resource "aws_secretsmanager_secret" "stripe" {
  name                    = "${local.prefix}stripe/api-key"
  description             = "Platform Stripe API key (JSON {\"apiKey\": \"rk_...\"}) - Connect platform account; replace the seeded secret key with a restricted key"
  recovery_window_in_days = local.recovery_window_in_days

  tags = {
    Environment = var.environment
  }
}

resource "aws_secretsmanager_secret_version" "stripe" {
  secret_id     = aws_secretsmanager_secret.stripe.id
  secret_string = jsonencode({ apiKey = var.stripe_secret_key })

  # Rotated by hand to a restricted key after first deploy - never revert it.
  lifecycle {
    ignore_changes = [secret_string]
  }
}

# Google Drive for the monthly AWS cost report (Booqy Console, AWS costs
# page). Created empty: the owner puts the OAuth web client in by hand,
#   {"client_id": "...", "client_secret": "..."}
# and platform-tenants adds the refresh token when an operator presses
# Connect Google Drive. No secret version here on purpose, so Terraform never
# holds or reverts the value. Empty = the console shows "not set up".
# Prod and dev must use the SAME OAuth client: with the drive.file scope a
# client only sees what it created itself, and both reports share one folder.
resource "aws_secretsmanager_secret" "cost_report_drive" {
  name                    = "${local.prefix}google-drive/cost-report"
  description             = "Google Drive OAuth for the AWS cost report (JSON client_id, client_secret set by hand; refresh_token written by Booqy Console)"
  recovery_window_in_days = local.recovery_window_in_days

  tags = {
    Environment = var.environment
  }
}
