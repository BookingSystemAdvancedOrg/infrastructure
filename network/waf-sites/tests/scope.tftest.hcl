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
      [for s in one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "bot-control"]).statement[0].managed_rule_group_statement[0].scope_down_statement[0].and_statement[0].statement :
      s.byte_match_statement[0].search_string if length(s.byte_match_statement) == 1] == ["/api/"]
      && [for s in one([for r in aws_wafv2_web_acl.sites.rule : r if r.name == "bot-control"]).statement[0].managed_rule_group_statement[0].scope_down_statement[0].and_statement[0].statement :
      s.not_statement[0].statement[0].byte_match_statement[0].search_string if length(s.not_statement) == 1] == ["GET", "HEAD", "OPTIONS"]
    )
    error_message = "Bot Control must inspect only writes to /api/*"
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
