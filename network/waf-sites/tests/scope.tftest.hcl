# What Bot Control inspects (and bills). Mocked AWS, nothing created:
#   terraform -chdir=network/waf-sites init -backend=false && terraform -chdir=network/waf-sites test

mock_provider "aws" {}

variables {
  environment = "dev"
}

run "bot_control_inspects_only_api_writes" {
  command = plan

  assert {
    condition = (
      jsonencode(one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "bot-control"]).statement[0].managed_rule_group_statement[0].scope_down_statement[0].and_statement)
      == jsonencode(one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "api-challenge"]).statement[0].and_statement)
    )
    error_message = "Bot Control must inspect exactly what api-challenge challenges"
  }

  # Targeted and counting: the sites' integration URL depends on it.
  assert {
    condition = (
      one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "bot-control"]).statement[0].managed_rule_group_statement[0].managed_rule_group_configs[0].aws_managed_rules_bot_control_rule_set[0].inspection_level == "TARGETED"
      && length(one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "bot-control"]).override_action[0].count) == 1
    )
    error_message = "Bot Control stays targeted and counting"
  }
}
