variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "user_table_arn" {
  description = "ARN of the user DynamoDB table - item-level access to the staff profiles"
  type        = string
  sensitive   = false
}

variable "user_pool_arn" {
  description = "ARN of the tenant (owner/staff) Cognito User Pool - scoped Admin* user-management access"
  type        = string
  sensitive   = false
}

variable "region" {
  description = "AWS region this Lambda's log group lives in"
  type        = string
  sensitive   = false
}

variable "user_backdrops_bucket_arn" {
  description = "ARN of the user backdrop image bucket (storage/s3/user-backdrops) - DeleteObject under admin/ when a user is deleted"
  type        = string
  sensitive   = false
}

variable "user_backdrops_table_arn" {
  description = "ARN of the user-backdrops table - a deleted user's items are deleted with them"
  type        = string
  sensitive   = false
}

variable "tenant_table_arn" {
  description = "ARN of the tenant table - UpdateItem on TENANT# rows only, for the revoked users on the restaurant's PROFILE row"
  type        = string
  sensitive   = false
}
