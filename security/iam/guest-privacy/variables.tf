variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "region" {
  type = string
}

variable "tenant_table_arn" {
  type = string
}

variable "consent_table_arn" {
  type = string
}

variable "marketing_table_arn" {
  type = string
}

variable "location_table_arn" {
  type = string
}

variable "guest_table_arns" {
  description = "Reservation, order and catering-requests table ARNs (export and erasure)"
  type        = list(string)
}

variable "catering_history_table_arn" {
  description = "catering-request-history table ARN (export of the guest's events; UpdateItem is still denied by the table's own policy)"
  type        = string
}

variable "catering_documents_bucket_arn" {
  description = "Catering documents bucket ARN (erasure deletes the guest's unlocked files under */offers/*)"
  type        = string
}

variable "stripe_secret_arn" {
  description = "ARN of the platform Stripe key secret (erasure deletes the guest's Stripe Customer)"
  type        = string
}
