# ADR-H test plan: the ledger is append only. moto (application tests) cannot
# enforce DynamoDB resource policies, so this asserts the Terraform side with
# an offline AWS provider with overridden resources (no AWS account, nothing created):
#   terraform -chdir=personalliggare init -backend=false && terraform -chdir=personalliggare test
# The real effect (Lambda role refused, TTL deletes still allowed) is
# unverified until it runs in AWS (STATUS.md).

# A real (offline) provider instead of mock_provider: mock providers refuse any
# ephemeral resource in the configuration (the pepper module has one), even
# when it is switched off. No call is made: every resource is overridden.
provider "aws" {
  region                      = "eu-north-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
}

override_data {
  target = data.aws_caller_identity.current
  values = { account_id = "123456789012" }
}

override_module {
  target          = module.pepper
  override_during = plan
  outputs         = { secret_arn = "arn:aws:secretsmanager:eu-north-1:123456789012:secret:test-pepper" }
}

variables {
  environment            = "dev"
  region                 = "eu-north-1"
  ecr_repository_url     = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-personalliggare"
  tenant_table_name      = "dev-tenant"
  location_table_name    = "dev-location"
  location_table_arn     = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-location"
  location_id_index_name = "byLocationId"
  user_table_name        = "dev-user"
  event_bus_name         = "dev-booqy-events"
  event_bus_arn          = "arn:aws:events:eu-north-1:123456789012:event-bus/dev-booqy-events"
  alert_topic_arn        = "arn:aws:sns:eu-north-1:123456789012:dev-alerts"
}

run "ledger_is_append_only" {
  command = plan

  override_resource {
    target          = aws_dynamodb_table.ledger
    override_during = plan
    values          = { arn = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-personalliggare-ledger" }
  }
  override_resource {
    target          = aws_dynamodb_table.state
    override_during = plan
    values          = { arn = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-personalliggare" }
  }
  override_resource {
    target          = aws_iam_role.fn
    override_during = plan
    values          = { arn = "arn:aws:iam::123456789012:role/dev-personalliggare-role" }
  }
  override_resource {
    target          = aws_lambda_function.fn
    override_during = plan
    values          = { arn = "arn:aws:lambda:eu-north-1:123456789012:function:dev-personalliggare", version = "1" }
  }
  override_resource {
    target          = aws_lambda_alias.live
    override_during = plan
    values          = { arn = "arn:aws:lambda:eu-north-1:123456789012:function:dev-personalliggare:live" }
  }

  assert {
    condition = toset(jsondecode(aws_dynamodb_resource_policy.ledger_append_only.policy).Statement[0].Action) == toset([
      "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:BatchWriteItem", "dynamodb:PartiQLUpdate", "dynamodb:PartiQLDelete",
    ])
    error_message = "The ledger resource policy must deny every mutation"
  }

  assert {
    condition = (jsondecode(aws_dynamodb_resource_policy.ledger_append_only.policy).Statement[0].Effect == "Deny"
    && jsondecode(aws_dynamodb_resource_policy.ledger_append_only.policy).Statement[0].Principal == "*")
    error_message = "The ledger policy must be a Deny for every principal"
  }

  assert {
    condition = toset([for s in jsondecode(aws_iam_role_policy.fn.policy).Statement : s.Action if s.Sid == "LedgerAppendAndRead"][0]) == toset([
      "dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:Query",
    ])
    error_message = "The role may only append to and read the ledger"
  }

  assert {
    condition     = aws_dynamodb_table.ledger.deletion_protection_enabled
    error_message = "Ledger deletion protection must be on in every environment"
  }

  assert {
    condition     = aws_dynamodb_table.ledger.ttl[0].enabled && aws_dynamodb_table.ledger.point_in_time_recovery[0].enabled
    error_message = "Ledger TTL and PITR must be on"
  }

  # The personal code adds ONE read statement for its own pepper and changes nothing on the ledger.
  assert {
    condition = (toset([for s in jsondecode(aws_iam_role_policy.fn.policy).Statement : s.Action if s.Sid == "CodePepper"][0]) == toset(["secretsmanager:GetSecretValue"])
    && length([for s in jsondecode(aws_iam_role_policy.fn.policy).Statement : s if s.Sid == "CodePepper"]) == 1)
    error_message = "The role may only read the code pepper secret"
  }

  assert {
    condition     = length(jsondecode(aws_iam_role_policy.fn.policy).Statement) == 5
    error_message = "Only the CodePepper statement was added to the role"
  }

  # The pepper secret comes from the (overridden) pepper module; the role reads exactly that ARN.
  assert {
    condition     = [for s in jsondecode(aws_iam_role_policy.fn.policy).Statement : s.Resource if s.Sid == "CodePepper"][0] == "arn:aws:secretsmanager:eu-north-1:123456789012:secret:test-pepper"
    error_message = "CodePepper must reference the pepper module's secret ARN"
  }
}
