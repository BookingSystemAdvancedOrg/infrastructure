# Two-step login on the restaurant pool is optional: a user turns it on in the
# admin app, nobody is asked for a code before that. Mocked AWS, nothing created:
#   terraform -chdir=storage/cognito init -backend=false && terraform -chdir=storage/cognito test

mock_provider "aws" {}

variables {
  environment                        = "dev"
  pre_token_generation_lambda_arn    = "arn:aws:lambda:eu-north-1:123456789012:function:dev-pre-token-generation:live"
  pre_token_generation_function_name = "dev-pre-token-generation"
  custom_message_lambda_arn          = "arn:aws:lambda:eu-north-1:123456789012:function:dev-cognito-custom-message:live"
  custom_message_function_name       = "dev-cognito-custom-message"
  admin_app_url                      = "https://restaurant.dev.booqy.se"
  invites_via_ses                    = false
  lambda_alias_name                  = "live"
  refresh_token_rotation_enabled     = true
}

run "two_step_login_is_optional_with_an_authenticator_app_only" {
  command = plan

  assert {
    condition     = aws_cognito_user_pool.this.mfa_configuration == "OPTIONAL"
    error_message = "OPTIONAL: ON would lock out every user who has no authenticator app"
  }

  assert {
    condition     = one(aws_cognito_user_pool.this.software_token_mfa_configuration).enabled
    error_message = "The second step is an authenticator app"
  }

  assert {
    condition     = length(aws_cognito_user_pool.this.sms_configuration) == 0 && length(aws_cognito_user_pool.this.email_mfa_configuration) == 0
    error_message = "No SMS or email codes"
  }
}

run "a_forgotten_password_is_still_reset_by_email_and_the_pool_is_protected" {
  command = plan

  assert {
    condition     = [for m in one(aws_cognito_user_pool.this.account_recovery_setting).recovery_mechanism : m.name] == ["verified_email"]
    error_message = "Password resets go to the verified email"
  }

  assert {
    condition     = aws_cognito_user_pool.this.deletion_protection == "ACTIVE"
    error_message = "The pool holds every restaurant's sign-ins: never deletable by mistake"
  }
}
