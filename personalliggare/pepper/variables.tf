variable "environment" {
  description = "The environment to deploy to (dev or prod)"
  type        = string
}

variable "prefix" {
  description = "Resource name prefix: empty in prod, \"<env>-\" elsewhere"
  type        = string
}
