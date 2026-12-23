# The offer history is evidence: nobody may edit or delete it, whatever their
# own role allows. That includes guest-privacy and data-retention, so a guest's
# erasure does not reach the offer documents yet. Exempting those two roles is
# a decision of its own; change this test together with the policy.
# Mocked AWS, nothing created:
#   terraform -chdir=storage/dynamodb/catering-request-history init -backend=false && terraform -chdir=storage/dynamodb/catering-request-history test

mock_provider "aws" {
  mock_resource "aws_dynamodb_table" {
    defaults = { arn = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-catering-request-history" }
  }
}

variables {
  environment = "dev"
}

run "history_cannot_be_changed_by_anyone" {
  # apply, not plan: the policy holds the table ARN, known only after apply.
  command = apply

  assert {
    condition = alltrue([
      for action in ["dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:BatchWriteItem", "dynamodb:PartiQLUpdate", "dynamodb:PartiQLDelete"] :
      anytrue([
        for s in jsondecode(aws_dynamodb_resource_policy.append_only.policy).Statement :
        s.Effect == "Deny" && s.Principal == "*" && contains(flatten([s.Action]), action)
        && s.Resource == aws_dynamodb_table.catering_request_history.arn && !can(s.Condition)
      ])
    ])
    error_message = "the catering history table must deny every edit and delete to every principal, without exemptions"
  }
}
