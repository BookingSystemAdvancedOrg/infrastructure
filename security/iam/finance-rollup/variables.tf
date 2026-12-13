variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "region" {
  type = string
}

variable "finance_table_arn" {
  type = string
}

variable "tenant_table_arn" {
  type = string
}

variable "location_table_arn" {
  type = string
}

variable "reservation_table_arn" {
  type = string
}

variable "order_table_arn" {
  type = string
}

variable "log_group_names" {
  description = "Log groups (names) the function may run Logs Insights queries over"
  type        = list(string)
}

variable "alert_topic_arn" {
  type = string
}

variable "aws_invoice_role_arn" {
  description = "Role in the account that lists the AWS invoices (the management account's booqy-invoice-reader), which the function may assume to list them. Empty: no sts:AssumeRole."
  type        = string
  default     = ""
}
