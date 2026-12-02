# The personal code pepper, in its own module so the ledger tests can
# override it (terraform test cannot mock ephemeral resources).
#
# Personal codes (check in with a six-digit code) are stored only as
# HMAC-SHA256(pepper, tenant + code), and the code tickets are signed with the
# same pepper (another domain string). The value is a plain string (the code
# reads SecretString, minimum 32 characters), generated once per environment by
# Terraform in CI through an ephemeral resource, so it is never stored in
# Terraform state; nobody seeds it by hand. Same pattern as the reservations
# link signing key.

ephemeral "aws_secretsmanager_random_password" "code_pepper" {
  password_length     = 48
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret" "code_pepper" {
  name                    = "${var.prefix}personalliggare/code-pepper"
  description             = "HMAC pepper for personalliggare personal codes and code tickets"
  recovery_window_in_days = var.environment == "prod" ? 30 : 7

  tags = {
    Environment = var.environment
  }
}

resource "aws_secretsmanager_secret_version" "code_pepper" {
  secret_id = aws_secretsmanager_secret.code_pepper.id
  # Bump secret_string_wo_version to rotate on purpose. This invalidates every
  # personal code (each person needs a new one), so do it only deliberately,
  # e.g. on a suspected leak.
  secret_string_wo         = ephemeral.aws_secretsmanager_random_password.code_pepper.random_password
  secret_string_wo_version = 1
}
