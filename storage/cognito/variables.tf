variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "pre_token_generation_lambda_arn" {
  description = "ARN of the pre-token-generation trigger (compute/lambda/pre-token-generation) that adds tenant_id and role claims"
  type        = string
  sensitive   = false
}

variable "pre_token_generation_function_name" {
  description = "Function name of the pre-token-generation trigger, for the Cognito invoke permission"
  type        = string
  sensitive   = false
}

variable "custom_message_lambda_arn" {
  description = "Alias ARN of the custom message trigger (compute/lambda/cognito-custom-message) that makes the forgot-password email a link - attached only when invites_via_ses is true"
  type        = string
  sensitive   = false
}

variable "custom_message_function_name" {
  description = "Function name of the custom message trigger, for the Cognito invoke permission"
  type        = string
  sensitive   = false
}

variable "admin_app_url" {
  description = "URL of the shared restaurant admin app, put into the invitation email"
  type        = string
  sensitive   = false
}

variable "invites_via_ses" {
  description = "Send invitation/reset emails through SES (DEVELOPER) instead of Cognito's capped built-in sender"
  type        = bool
  sensitive   = false
  default     = false
}

variable "ses_identity_arn" {
  description = "ARN of the verified SES identity Cognito sends from when invites_via_ses is true"
  type        = string
  sensitive   = false
  default     = ""
}

variable "invite_from_address" {
  description = "From address for invitation emails when invites_via_ses is true, e.g. Plattformen <noreply@mail.example.se>"
  type        = string
  sensitive   = false
  default     = ""
}

variable "lambda_alias_name" {
  description = "Alias every Lambda is invoked through (compute/lambda/*/alias.tf) - resource-policy permissions must be granted on it"
  type        = string
  default     = "live"
}

variable "refresh_token_rotation_enabled" {
  description = "Rotate refresh tokens on every use (and turn off ALLOW_REFRESH_TOKEN_AUTH). Only after the manage-auth release with GetTokensFromRefreshToken is live."
  type        = bool
  default     = false
}
