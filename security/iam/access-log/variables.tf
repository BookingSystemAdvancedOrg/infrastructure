variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
}

variable "access_log_table_arn" {
  description = "ARN of the Booqy support access log table"
  type        = string
}

variable "reader_role_names" {
  description = "Roles that may read the log, keyed by a static name"
  type        = map(string)
}

variable "writer_role_names" {
  description = "Roles that may add rows to the log, keyed by a static name"
  type        = map(string)
}
