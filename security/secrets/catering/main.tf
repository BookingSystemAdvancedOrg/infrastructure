# Secrets for the catering workflow, in Secrets Manager rather than Lambda
# environment variables: an environment variable is readable by anyone who
# can run lambda:GetFunctionConfiguration, while each secret here is
# readable only by the specific roles granted secretsmanager:GetSecretValue
# on it (see the security/iam/catering-* modules).
#
# All of these are PLATFORM-level (one per environment, shared by every
# tenant): the platform holds one BankID signing-provider contract, and a
# magic link carries its locationId, which already pins the tenant. The Stripe key moved to security/secrets/platform - with
# Stripe Connect it's the platform account's key, not a catering one.
#
# Two ways values get in:
#
#   1. Generated here     - link-signing-key. Terraform creates a random
#                           value once; ignore_changes keeps it stable.
#   2. signing-provider   - prod: Terraform creates the empty secret and
#                           the value (Booqy's BankID RP certificate from
#                           SEB) is installed by hand with
#                           scripts/bankid-install-cert.sh
#                           (docs/PLATFORM-SETUP.md). Until it's set, the
#                           Lambdas that read it fail loudly.
#                           Other environments: Terraform writes the
#                           non-secret test-mode value (see below).

locals {
  prefix = var.environment == "prod" ? "" : "${var.environment}-"
  # Prod keeps the full 30-day recovery window; dev deletes after 7 days so
  # a teardown/re-create cycle isn't blocked for a month.
  recovery_window_in_days = var.environment == "prod" ? 30 : 7
}

# HMAC-SHA256 key behind the customer magic links. A link carries
# requestId + HMAC(key, "<locationId>#<requestId>#<linkVersion>"), so any
# component holding this key (catering-requests, NotificationFn,
# catering-customer) can build or verify a link without the raw token ever
# being stored. Bumping a request's linkVersion revokes its old links.
resource "aws_secretsmanager_secret" "link_signing_key" {
  name                    = "${local.prefix}catering/link-signing-key"
  description             = "HMAC key for catering customer magic links"
  recovery_window_in_days = local.recovery_window_in_days

  tags = {
    Environment = var.environment
  }
}

ephemeral "aws_secretsmanager_random_password" "link_signing_key" {
  password_length     = 64
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret_version" "link_signing_key" {
  secret_id                = aws_secretsmanager_secret.link_signing_key.id
  secret_string_wo         = ephemeral.aws_secretsmanager_random_password.link_signing_key.random_password
  secret_string_wo_version = 1 # bump to rotate - every existing customer link stops working
}

# Catering signing provider (application shared/signing.py), JSON;
# "provider" picks the implementation:
#   { "provider": "simulator" }                       dev and tests only
#   { "provider": "bankid_direct", "environment": "prod",
#     "certPem": "...", "keyPem": "...", "keyPassword": "..." (optional,
#     only for an encrypted key), "caPem": "..." (optional, defaults to the
#     bundled BankID root CA) }
#     BankID RP API v6 directly (application shared/bankid.py), with
#     Booqy's RP certificate from SEB. Installed by
#     scripts/bankid-install-cert.sh, never by Terraform.
#   { "provider": "bankid_direct", "environment": "test" }
#     BankID's test environment with BankID's public test RP certificate,
#     bundled in the application (shared/bankid_certs/), so no credentials
#     are needed.
resource "aws_secretsmanager_secret" "signing_provider" {
  name                    = "${local.prefix}catering/signing-provider"
  description             = "BankID signing provider settings and RP certificate (JSON)"
  recovery_window_in_days = local.recovery_window_in_days

  tags = {
    Environment = var.environment
  }
}

# Non-prod: BankID test mode. The value is public and non-secret (the app
# uses BankID's published test RP certificate bundled in the image), so it
# is safe in Terraform state and keeps dev reproducible. Prod has no version
# resource here: its value holds Booqy's real RP certificate and private
# key and is set by hand, so Terraform never sees or overwrites it.
# version_stages pins AWSCURRENT to this version, so a value put by hand in
# dev (e.g. the simulator) is moved back by the next apply.
resource "aws_secretsmanager_secret_version" "signing_provider_test" {
  count = var.environment == "prod" ? 0 : 1

  secret_id = aws_secretsmanager_secret.signing_provider.id
  secret_string = jsonencode({
    provider    = "bankid_direct"
    environment = "test"
  })
  version_stages = ["AWSCURRENT"]
}
