variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "role_arn" {
  description = "ARN of the NotificationFn execution role (security/iam/notification)"
  type        = string
  sensitive   = true
}

variable "role_name" {
  description = "Name of the same role - failures.tf lets it send to the failed-notices queue"
  type        = string
  sensitive   = false
}

variable "alert_topic_arn" {
  description = "SNS topic for the error and failed-notices alarms (monitoring/alerts)"
  type        = string
  sensitive   = false
}

variable "ecr_repository_url" {
  description = "Repository URL of the NotificationFn ECR repository (storage/ecr/notification) - the repo itself is owned there, not created in this module"
  type        = string
  sensitive   = true
}

variable "no_reply_email_address" {
  description = "No-reply email address used as the SES 'from' address, passed as an environment variable for the handler's SDK calls"
  type        = string
  sensitive   = false
}

variable "admin_dashboard_url" {
  description = "Base URL of the admin front-end (private CloudFront distribution), passed as an environment variable so the handler can build a link-only catering-request notification email - e.g. https://<distribution_domain_name>"
  type        = string
  sensitive   = false
}

variable "customer_site_url" {
  description = "Base URL of the customer front-end (public CloudFront distribution), e.g. https://<distribution_domain_name> - base of the magic links in catering customer emails"
  type        = string
  sensitive   = false
}

variable "catering_link_signing_key_secret_arn" {
  description = "ARN of the catering magic-link HMAC key secret - the handler rebuilds each customer's link with it"
  type        = string
  sensitive   = false
}

variable "tenant_table_name" {
  description = "Name of the tenant DynamoDB table - read by the shared tenant-context check (tenant status, plan features, Stripe account, sender)"
  type        = string
  sensitive   = false
}

variable "location_table_name" {
  description = "Name of the location DynamoDB table, passed as an environment variable"
  type        = string
  sensitive   = false
}

variable "location_id_index_name" {
  description = "Name of the location table's locationId GSI - resolves a {locationId} from the URL to its tenant"
  type        = string
  sensitive   = false
}

variable "reservation_link_key_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the HMAC key behind guests' manage links (security/secrets/reservations)"
  type        = string
  sensitive   = false
}

variable "reservation_table_name" {
  description = "Name of the reservation table - the function tells its stream records apart from the order/catering streams by it"
  type        = string
  sensitive   = false
}

variable "order_table_name" {
  description = "Name of the order table - routes its stream records (food order messages)"
  type        = string
  sensitive   = false
}

variable "catering_requests_table_name" {
  description = "Name of the catering-requests table - routes its stream records (catering messages)"
  type        = string
  sensitive   = false
}

variable "mail_outbox_bucket_name" {
  description = "Dev mail outbox bucket - when set, a best-effort copy of every email and SMS is saved there; dev still sends for real except to fiction recipients. Empty string = no copy (always in prod)."
  type        = string
  sensitive   = false
  default     = ""
}

variable "finance_table_name" {
  description = "The finance table whose per-day counters (emails, sms) this function bumps, passed as an environment variable"
  type        = string
}

variable "site_domain" {
  description = "Zone of the restaurants' slug addresses (<slug>.<site_domain>), the guest link base without an own domain; \"\" = off"
  type        = string
  default     = ""
}

variable "request_guard_table_name" {
  description = "The request-guard table holding the sent#<hash> notice markers, passed as REQUEST_GUARD_TABLE_NAME"
  type        = string
}

variable "short_link_base" {
  description = "Base of the short manage links in SMS (<base>/<code>), served by get-reservation's GET /k/{code}; used while the restaurant's own site is not live"
  type        = string
}

variable "sms_monthly_spend_limit_usd" {
  description = "The account's monthly SMS spend limit in USD (root variable of the same name), turned into SMS_PLATFORM_PARTS_PER_MONTH; null = no cap"
  type        = number
  default     = null
}
