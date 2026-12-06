variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
}

variable "tenant_table_name" {
  description = "Name of the tenant table; the log table is named after it"
  type        = string
}
