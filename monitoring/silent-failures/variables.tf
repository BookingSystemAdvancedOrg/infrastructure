variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
}

variable "alert_topic_arn" {
  description = "SNS topic the alarms email (monitoring/alerts)"
  type        = string
}

variable "pre_token_generation_function_name" {
  description = "The tenant pool's pre token generation trigger"
  type        = string
}

variable "account_email_function_names" {
  description = "The custom message trigger of each user pool (tenant, operator)"
  type        = map(string)
}

variable "demo_request_enabled" {
  description = "Whether the demo-request function exists (a plain bool, so the alarm count is known at plan time)"
  type        = bool
}

variable "demo_request_function_name" {
  description = "The demo-request function (used when demo_request_enabled)"
  type        = string
  default     = ""
}

variable "marketing_send_function_name" {
  description = "The marketing-send function"
  type        = string
}

variable "marketing_sync_function_name" {
  description = "The marketing-sync function"
  type        = string
}

variable "order_payment_function_names" {
  description = "The functions that settle a payment, by role (order webhook, order status page, event tickets, gift cards)"
  type        = map(string)
}

variable "checkout_function_name" {
  description = "The function that places an order and reserves its gift card (payment-intent)"
  type        = string
}

variable "gift_cards_function_name" {
  description = "The function that settles gift card debits every night (gift-cards)"
  type        = string
}

variable "stripe_function_names" {
  description = "Every function that calls Stripe with the platform key through the application's shared/stripe_client, by function"
  type        = map(string)
}

variable "notification_function_name" {
  description = "The function that sends email and SMS (notification)"
  type        = string
}
