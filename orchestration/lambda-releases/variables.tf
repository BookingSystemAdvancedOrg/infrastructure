variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
  sensitive   = false
}

variable "functions" {
  description = "Container-image Lambdas released through CodeDeploy: map of function name to its alias name. error_rate_alarm = true rolls back on an error rate instead of an error count"
  type = map(object({
    alias_name       = string
    error_rate_alarm = optional(bool, false)
  }))
  sensitive = false
}

variable "traffic_shift_type" {
  description = "AllAtOnce, TimeBasedCanary (percentage for interval minutes, then 100%) or TimeBasedLinear (percentage more every interval minutes)"
  type        = string
  sensitive   = false

  validation {
    condition     = contains(["AllAtOnce", "TimeBasedCanary", "TimeBasedLinear"], var.traffic_shift_type)
    error_message = "traffic_shift_type must be AllAtOnce, TimeBasedCanary or TimeBasedLinear."
  }
}

variable "traffic_shift_percentage" {
  description = "Canary: share of traffic on green during the window. Linear: share added every interval. Ignored for AllAtOnce"
  type        = number
  default     = 10
  sensitive   = false
}

variable "traffic_shift_interval_minutes" {
  description = "Canary: minutes before the rest of the traffic moves. Linear: minutes between steps. Ignored for AllAtOnce"
  type        = number
  default     = 5
  sensitive   = false
}

variable "rollback_alarms_enabled" {
  description = "Create the per-function error alarms and the shared throttle alarm and roll releases back when they fire. Each alarm is billed monthly even when idle, so this is meant for prod only"
  type        = bool
  sensitive   = false
}

variable "alert_topic_arn" {
  description = "Platform alerts SNS topic (monitoring/alerts) - rollback alarms and release results are emailed through it"
  type        = string
  sensitive   = false
}

variable "error_rate_threshold_percent" {
  description = "Error rate (%) on a function's live alias, within one minute, that rolls a release back (functions with error_rate_alarm)"
  type        = number
  default     = 5
  sensitive   = false
}

variable "min_errors" {
  description = "Errors in a minute on a live alias that roll a release back (with error_rate_alarm: before the rate counts). Stops a single error from rolling a release back"
  type        = number
  default     = 3
  sensitive   = false
}

variable "throttle_threshold" {
  description = "Throttled invocations in the whole account (without throttle_excluded_function), within one minute, that roll a release back"
  type        = number
  default     = 5
  sensitive   = false
}

variable "throttle_excluded_function" {
  description = "Function left out of the shared throttle alarm: one that its own reserved concurrency throttles while the account has room (site-translate)"
  type        = string
  sensitive   = false
}
