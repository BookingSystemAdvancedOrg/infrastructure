variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "trusted_role_arns" {
  description = "Role ARNs in other accounts that may assume this role (prod's finance-rollup execution role)"
  type        = list(string)
}
