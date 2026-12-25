
variable "env" {
  type        = string
  description = "The environment to deploy to (dev or prod)"
  sensitive   = false
}
variable "aws_region" {
  type        = string
  description = "The AWS region to deploy to"
  sensitive   = false
}
variable "no_reply_email_address" {
  type        = string
  description = "The email address to use for sending no-reply emails"
  sensitive   = false
}
variable "stripe_api_version" {
  type        = string
  description = "Pinned Stripe API version the Lambdas are coded against, e.g. 2026-07-29.dahlia"
  sensitive   = false
}
variable "stripe_secret_key" {
  type        = string
  description = "Secret API key (sk_... or rk_...) of YOUR platform Stripe account - sandbox for dev, live for prod. Restaurants are Connect accounts under it; their keys are never needed. Used by Terraform (webhook endpoints), the onboarding workflow (creating connected accounts) and to seed the platform Stripe secret the Lambdas read."
  sensitive   = true
  # Dev never touches live Stripe, prod never the sandbox (the Lambdas check
  # the same at runtime: application shared/stripe_mode.py).
  validation {
    condition     = startswith(var.stripe_secret_key, var.env == "prod" ? "sk_live_" : "sk_test_") || startswith(var.stripe_secret_key, var.env == "prod" ? "rk_live_" : "rk_test_")
    error_message = "stripe_secret_key must be a live key (sk_live_/rk_live_) in prod and a sandbox key (sk_test_/rk_test_) everywhere else."
  }
}
variable "github_org" {
  type        = string
  description = "Shared GitHub organization all OIDC-trusted repos live under - combined with each *_repo variable below to build the \"org/repo-name\" each role's trust policy matches against"
  sensitive   = false
}
variable "customer_frontend_repo" {
  type        = string
  description = "Customer front-end repo name (no org prefix) - trusted by security/iam/oidc/customer-front-end-role's trust policy"
  sensitive   = false
}
variable "admin_frontend_repo" {
  type        = string
  description = "Admin front-end repo name (no org prefix) - trusted by security/iam/oidc/admin-front-end-role's trust policy"
  sensitive   = false
}
variable "backend_repo" {
  type        = string
  description = "Backend repo name (no org prefix) - trusted by security/iam/oidc/back-end-role's trust policy"
  sensitive   = false
}
variable "platform_admin_frontend_repo" {
  type        = string
  description = "Operator console repo name (no org prefix), e.g. booqy-console - holds the operator web app AND the platform-tenants Lambda; trusted by security/iam/oidc/platform-admin-front-end-role to deploy both"
  sensitive   = false
}
variable "demo_request_recipient" {
  description = "Where the public page's \"Boka en demo\" requests are emailed. In the SES sandbox it must be a verified identity (or on a verified domain)."
  type        = string
  sensitive   = false
  default     = "support@ithjalparna.se"
}

variable "support_email_address" {
  description = "Where restaurant owners' replies to news from Booqy Console go (Reply-To); the default on the Mail page's brand template"
  type        = string
  sensitive   = false
  default     = "support@ithjalparna.se"
}

variable "website_repo" {
  type        = string
  description = "Repo name (no org prefix) of the public page on <platform_domain> - trusted by security/iam/oidc/website-deploy-role to deploy it"
  sensitive   = false
  default     = "booqy-website"
}
variable "platform_operator_emails" {
  type        = list(string)
  description = "Platform operators (you): the bootstrap accounts of the separate operator user pool (MFA required) that alone can call /platform/*. No longer applied: operators are managed in Booqy Console (Operators), where an owner can change an e-mail. Kept as the record of who bootstrapped each environment."
  sensitive   = false

  validation {
    condition     = length(var.platform_operator_emails) > 0
    error_message = "At least one platform operator is required - otherwise nobody can create tenants."
  }
}
variable "platform_owner_usernames" {
  type        = list(string)
  description = "Cognito usernames (the sub, not the e-mail) of the operators who are owners (platform_owner group): they may change any operator's e-mail and are the only ones who disable or delete an owner. Empty = nobody can change an e-mail."
  sensitive   = false
  default     = []

  validation {
    condition     = alltrue([for u in var.platform_owner_usernames : can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", u))])
    error_message = "platform_owner_usernames takes Cognito usernames (the sub UUID), not e-mail addresses."
  }
}
variable "platform_domain" {
  type        = string
  description = "Domain the platform owns, e.g. bokning.example.se. Empty (default) switches off everything that needs it: tenant subdomains (<slug>.<domain>), customer custom domains (CloudFront multi-tenant distribution), restaurang./admin. aliases and the SES sending domain. Setting it creates a Route 53 hosted zone - delegate the domain to the name servers in the platform_domain_name_servers output."
  sensitive   = false
  default     = ""

  validation {
    condition     = var.platform_domain == "" || can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.platform_domain))
    error_message = "platform_domain must be a lowercase domain name like bokning.example.se, or empty."
  }
}
variable "platform_domain_zone_id" {
  type        = string
  description = "ID of an EXISTING Route 53 hosted zone for platform_domain to adopt instead of creating a new one: prod - the zone Route 53 created when the domain was registered (already the domain's name servers); dev - the dev.<domain> zone created by hand and delegated from prod before the first apply (the wildcard certificate validates in it). Empty = Terraform creates the zone."
  sensitive   = false
  default     = ""
}

variable "platform_subdomain_delegations" {
  type        = map(list(string))
  description = "Subdomains of platform_domain served by ANOTHER account's hosted zone: label => that zone's 4 name servers. Prod sets { dev = [...] } so dev.<domain> is answered by the dev account."
  sensitive   = false
  default     = {}

  validation {
    condition = alltrue([
      for label, ns in var.platform_subdomain_delegations :
      can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", label)) && length(ns) >= 2
    ])
    error_message = "platform_subdomain_delegations: lowercase labels (e.g. dev), each with at least 2 name servers."
  }
}

variable "tenant_sites_enabled" {
  type        = bool
  description = "Serve restaurant websites (the shared customer-front-end build) on each restaurant's own domain, attached from Booqy Console: CloudFront multi-tenant distribution + connection group, one CNAME per restaurant. Off = custom domains are refused and the platform domain is used only for restaurang. (admin app), admin. (Booqy Console) and mail. (SES)."
  sensitive   = false
  default     = false
}

variable "tenant_subdomains_enabled" {
  type        = bool
  description = "Also give every restaurant <slug>.<platform_domain> at onboarding (*.<domain> record). Needs tenant_sites_enabled. Off = own domains only."
  sensitive   = false
  default     = false
}

variable "plans" {
  type = map(object({
    name          = string
    max_locations = number
    features      = map(bool)
    price_sek     = number
    limits        = optional(map(number), {})
  }))
  description = "Plan catalog (packages you sell). A tenant's limits are copied from its plan when the plan is assigned and can be overridden per tenant from the platform dashboard - no deploy either way. Feature keys: reservations, ordering, catering, marketing (visit statistics and email campaigns to guests who opted in); metaAds, guestCrm, googleBusiness, giftCards, waitlist, socialPosting, personalliggare, accountingSync, dishMargin, events, phoneAgent (false until each ships). limits: numeric plan limits: phoneAgentMinutesPerMonth (0-100000, missing = 0) and smsPerMonth (guest SMS per calendar month, 0-100000; over it the guest gets the message by e-mail; missing = the contract default 300). price_sek: the monthly price excluding VAT (SMS included), invoiced in advance on the 1st for that calendar month through Stripe on the platform account; a changed price applies to customers on the plan's price from the next billing period (a customer's own price is not affected). \"free\" is reserved: Booqy Console's Free plan (no charge, growth's features, 300 SMS a month) is derived from growth, not listed here."
  sensitive   = false
  default = {
    starter = {
      name          = "Bas"
      max_locations = 1
      features      = { reservations = true, ordering = true, catering = false, marketing = false }
      price_sek     = 1995
      limits        = { smsPerMonth = 600, phoneAgentMinutesPerMonth = 0 }
    }
    plus = {
      name          = "Plus"
      max_locations = 2
      features      = { reservations = true, ordering = true, catering = true, marketing = true }
      price_sek     = 4695
      limits        = { smsPerMonth = 1500, phoneAgentMinutesPerMonth = 0 }
    }
    growth = {
      name          = "Pro"
      max_locations = 3
      features      = { reservations = true, ordering = true, catering = true, marketing = true }
      price_sek     = 4995
      limits        = { smsPerMonth = 2500, phoneAgentMinutesPerMonth = 300 }
    }
  }

  validation {
    condition     = !contains(keys(var.plans), "free") && contains(keys(var.plans), "growth")
    error_message = "\"free\" is reserved for Booqy Console's Free plan (derived from growth), and growth must exist."
  }

  validation {
    condition     = alltrue([for p in var.plans : p.price_sek >= 0 && floor(p.price_sek) == p.price_sek])
    error_message = "price_sek must be a whole number of SEK per month (0 or more)."
  }

  validation {
    condition = alltrue(flatten([for p in var.plans : [
      for name, value in p.limits :
      contains(["phoneAgentMinutesPerMonth", "smsPerMonth"], name) && value >= 0 && floor(value) == value
      && value <= lookup({ phoneAgentMinutesPerMonth = 100000, smsPerMonth = 100000 }, name, 0)
    ]]))
    error_message = "limits: only phoneAgentMinutesPerMonth and smsPerMonth (a whole number from 0 to 100000)."
  }
}

# Phone agent prices (ADR-L 10). 0 = no invoice line: the
# invoicing run skips 0-priced lines (like SMS), so nothing is billed until
# the owner sets them. Read by platform-tenants (BILLING_PHONE_AGENT_*).
variable "phone_agent_location_price_sek" {
  type        = number
  description = "Monthly price excluding VAT per location with the phone agent enabled (BILLING_PHONE_AGENT_LOCATION_PRICE_SEK). Whole SEK, 0 = not invoiced."
  sensitive   = false
  default     = 0

  validation {
    condition     = var.phone_agent_location_price_sek >= 0 && floor(var.phone_agent_location_price_sek) == var.phone_agent_location_price_sek
    error_message = "phone_agent_location_price_sek must be a whole number of SEK (0 or more)."
  }
}

variable "phone_agent_minute_price_sek" {
  type        = number
  description = "Price excluding VAT per phone agent minute above the plan's included minutes (BILLING_PHONE_AGENT_MINUTE_PRICE_SEK). SEK with at most two decimals, 0 = not invoiced."
  sensitive   = false
  default     = 0

  validation {
    condition     = var.phone_agent_minute_price_sek >= 0 && floor(var.phone_agent_minute_price_sek * 100) == var.phone_agent_minute_price_sek * 100
    error_message = "phone_agent_minute_price_sek must be 0 or more with at most two decimals (öre)."
  }
}

# --- Finance: subscription invoicing and the cost/margin figures -------------
variable "billing_days_until_due" {
  type        = number
  description = "Days a restaurant has to pay a subscription invoice sent by email (Stripe collection method send_invoice)."
  sensitive   = false
  default     = 30
}
variable "billing_suspend_after_days" {
  type        = number
  description = "A customer whose invoice has been past due this many days is suspended automatically by the daily dunning task (resumed when paid). 0 = never (the owner chose reminders and fees, 2026-11-14): overdue customers are shown in Booqy Console instead."
  sensitive   = false
  default     = 0
}
variable "billing_days_until_due_no_card" {
  type        = number
  description = "Days to pay the monthly invoice (in advance, on the 1st) while the restaurant has no card on file: it is emailed (send_invoice) until the owner adds a card in Booqy Admin. billing_days_until_due applies when the operator chose Invoice for the customer."
  sensitive   = false
  default     = 10
}
variable "billing_reminder_steps" {
  type        = list(number)
  description = "Days after the due date when the restaurant gets a payment reminder by email and the operators get the same step through the alerts topic (once per invoice and step). The reminder fee comes with the first step, the förseningsersättning at billing_late_fee_after_days."
  sensitive   = false
  default     = [3, 7, 14]
}
variable "billing_final_notice_days" {
  type        = number
  description = "Days after the due date for the final notice (sista påminnelse) to the restaurant and the operators. Nothing is paused automatically. 0 = none."
  sensitive   = false
  default     = 30
}
variable "billing_reminder_fee_sek" {
  type        = number
  description = "Påminnelseavgift (VAT-free) charged once per late invoice with the first reminder, only because the restaurant terms state it. The förseningsersättning is reduced by it (4 a § lagen 1981:739). 0 = none."
  sensitive   = false
  default     = 60
}
variable "billing_seller" {
  type = object({
    name       = string
    address    = string
    org_number = string
    vat_number = string
    seat       = string
    f_skatt    = bool
  })
  description = "Booqy's own details printed on every invoice (mervärdesskattelagen 17 kap 24 §): legal name, address, organisation number, VAT number, registered office (säte) and F-skatt. Not secret. Prod refuses to invoice while name, address, org_number or vat_number is empty (each run emails the operators the failure); a prod plan warns until they are set (check billing_seller_prod)."
  sensitive   = false
  default = {
    name       = "IT Hjälparna Nordic AB"
    address    = ""
    org_number = ""
    vat_number = ""
    seat       = ""
    f_skatt    = false
  }
}
variable "billing_late_fee_sek" {
  type        = number
  description = "Förseningsersättning (4 a § lagen (1981:739) om ersättning för inkassokostnader m.m., VAT-free), once per invoice still unpaid billing_late_fee_after_days days after its due date, less any reminder fee already charged on it; 450 kr for a company customer. On a separate fee invoice. 0 = none."
  sensitive   = false
  default     = 450
}
variable "billing_late_fee_after_days" {
  type        = number
  description = "Days after the due date when the förseningsersättning is charged (the second reminder step)."
  sensitive   = false
  default     = 7
}
variable "billing_reference_rate_pct" {
  type        = number
  description = "The Riksbank reference rate (referensränta) in percent, set twice a year (1 January and 1 July). Default interest on late payments is this plus billing_interest_margin_pct per year (räntelagen). Update it in tfvars when the Riksbank changes it."
  sensitive   = false
  default     = 2.0
}
variable "billing_interest_margin_pct" {
  type        = number
  description = "Percentage points added to the reference rate for interest on late payments (dröjsmålsränta, räntelagen 6 §). Interest is charged, VAT-free, on the overdue amount for the days from the due date to the payment, on a separate fee invoice."
  sensitive   = false
  default     = 8
}
variable "billing_notice_months" {
  type        = number
  description = "Notice period for a customer on subscription terms: a cancellation takes effect this many months after the end of the current calendar month (the customer pays that many more monthly invoices, in advance). A customer in a try-out period leaves at the end of the current month instead."
  sensitive   = false
  default     = 3
}
variable "billing_trial_months" {
  type        = number
  description = "A customer started on try-out terms becomes a subscription (with the notice period) automatically after this many months, unless converted earlier from Booqy Console. 0 = never automatically."
  sensitive   = false
  default     = 6
}
variable "billing_invoicing_schedule" {
  type        = string
  description = "EventBridge Scheduler expression (UTC) for the invoicing run. Daily: on the 1st platform-tenants invoices every restaurant for that calendar month in advance (the card on file is charged, else the invoice is emailed); on an agreement's first day (a start, or the first paid day after Free) the rest of that month, pro rata; an agreement on the old 25th-in-arrears cycle gets one closing invoice and continues in advance. SMS are included, never invoiced. Other days only catch up. After finance-rollup (04:30 UTC) and the dunning task (05:00 UTC)."
  sensitive   = false
  default     = "cron(30 5 * * ? *)"
}
variable "billing_dunning_schedule" {
  type        = string
  description = "EventBridge Scheduler expression (UTC) for the dunning task: platform-tenants sends the payment reminders (restaurant and operators), charges the reminder fee, förseningsersättning and interest, emails the operators' overdue list (prod, when new or weekly), and handles the Free plan and try-outs."
  sensitive   = false
  default     = "cron(0 5 * * ? *)"
}
variable "finance_rollup_schedule" {
  type        = string
  description = "EventBridge Scheduler expression (UTC) for finance-rollup: pulls the account's cost from Cost Explorer, counts usage per customer and writes the per-day figures the Finance page reads. AWS has yesterday's cost ready a few hours after midnight UTC."
  sensitive   = false
  default     = "cron(30 4 * * ? *)"
}
variable "aws_invoice_account_id" {
  type        = string
  description = "The AWS account whose invoice summaries finance-rollup lists (AWS Invoicing API) for the AWS costs page: the management account, 388343452097, in both environments, the only one that sees every invoice of the Organization. Empty: the invoice step is skipped."
  sensitive   = false
  default     = ""
}
variable "aws_invoice_role_arn" {
  type        = string
  description = "Role finance-rollup assumes to read the invoices when they are in another account (both environments: the management account's booqy-invoice-reader, defined in the aws-accounts repo). Empty: the function's own role reads them."
  sensitive   = false
  default     = ""
}
variable "aws_invoice_reader_trusted_role_arns" {
  type        = list(string)
  description = "Roles in other accounts that may assume <env>-aws-invoice-reader in this account, which may only list invoice summaries. Unused since the invoices are read from the management account (empty in both environments): no reader role."
  sensitive   = false
  default     = []
}
variable "insights_rollup_schedule" {
  type        = string
  description = "EventBridge Scheduler expression (UTC) for insights-rollup: recomputes every restaurant location's figures for the last days (Statistik in the admin app). After midnight in Sweden, before anyone opens the admin."
  sensitive   = false
  default     = "cron(30 2 * * ? *)"
}
variable "cost_allocation" {
  type = object({
    baseline = list(string)
    email    = list(string)
    sms      = list(string)
  })
  description = "How each AWS service's daily cost is split between customers (Cost Explorer service names). baseline: shared platform cost split equally over the customers active that day. email: split by emails sent. sms: split by SMS sent. Every other service is split by API requests. Move a service between lists without a code change."
  sensitive   = false
  default = {
    baseline = [
      "Amazon Route 53",
      "AWS Secrets Manager",
      "AWS Key Management Service",
      "Amazon Elastic Container Registry (ECR)",
      "Amazon EC2 Container Registry (ECR)",
      "AWS Config",
      "AWS CloudTrail",
      "AWS Support (Developer)",
      "AWS Support (Business)",
      "Tax",
      "AWS Cost Explorer",
      "Amazon Registrar",
    ]
    email = ["Amazon Simple Email Service"]
    # SMS are billed as "AWS End User Messaging" (SNS sends through it); the
    # old SNS name stays for the few SNS charges that remain.
    sms = ["AWS End User Messaging", "Amazon Simple Notification Service"]
  }
}
variable "default_tax_rates" {
  type = map(object({
    display_name = string
    percentage   = number
    inclusive    = bool
  }))
  description = "VAT rates the onboarding workflow creates on every new restaurant's connected Stripe account, keyed by how the Lambdas refer to them (e.g. food, delivery). The resulting txr_ ids are stored per tenant (PROFILE.stripe.taxRates). Set once an accountant has confirmed them; empty means none are created."
  sensitive   = false
  default     = {}
}
variable "cognito_invites_via_ses" {
  type        = bool
  description = "Send Cognito invitation/reset emails through SES (no daily cap, your sender address) instead of Cognito's built-in sender (max 50 emails/day). Turn on once the SES identity is verified and production access is granted - see docs/PLATFORM-SETUP.md."
  sensitive   = false
  default     = false
}
variable "mail_outbox" {
  type        = bool
  description = "Dev only: keep a best-effort copy of every platform email and SMS in a private S3 outbox (read in Booqy Console, \"Mail outbox\"). Dev still sends for real through SES and SNS to everyone except fiction recipients (fake addresses and numbers of dev twins). Must stay false in prod."
  sensitive   = false
  default     = false

  validation {
    condition     = !var.mail_outbox || var.env != "prod"
    error_message = "mail_outbox can't be turned on in prod - prod keeps no outbox copies of guest mail."
  }
}
variable "dlq_replay_interval_minutes" {
  type        = number
  description = "How often dlq-replay drains the dead-letter queues, in minutes - short in dev and prod (prod 15) so failed sends replay within minutes; keep it under 1440 (24h) so stream records can still be re-read"
  sensitive   = false

  validation {
    condition     = var.dlq_replay_interval_minutes >= 1 && var.dlq_replay_interval_minutes < 1440
    error_message = "dlq_replay_interval_minutes must be between 1 and 1439 (stream records expire after 24 hours)."
  }
}
variable "alert_emails" {
  type        = list(string)
  description = "Email addresses that receive alerts about failed background work (dead-letter queues) (SNS) - each gets a confirmation email after the first apply"
  sensitive   = false
}
variable "bot_check_enforced" {
  description = "Guest form posts (booking, order, catering request, gift card, waiting list, ticket, newsletter) must come through a restaurant site's /api/* (AWS WAF bot check, network/waf-sites). Turn on per environment once every live site runs a site-kit with the WAF client; until then the WAF still checks the sites that use /api/*."
  type        = bool
  sensitive   = false
  default     = false
}
variable "site_translate_ip_requests_per_5min" {
  description = "Site languages (POST /translate): requests per viewer IP per 5 minutes; over it the API answers 429"
  type        = number
  sensitive   = false
  default     = 120
}
variable "site_translate_ip_chars_per_hour" {
  description = "Site languages: new (billed, not cached) characters per viewer IP per hour; over it the strings stay Swedish (the restaurant and platform caps bound the cost)"
  type        = number
  sensitive   = false
  default     = 200000
}
variable "site_translate_tenant_chars_per_30d" {
  description = "Site languages: new (billed) characters per restaurant per 30 days (500,000 is about 7.50 USD); over it the strings stay Swedish"
  type        = number
  sensitive   = false
  default     = 500000
}
variable "site_translate_global_chars_per_30d" {
  description = "Site languages: new (billed) characters for the whole platform per 30 days (5,000,000 is about 75 USD); over it the strings stay Swedish"
  type        = number
  sensitive   = false
  default     = 5000000
}
variable "stripe_publishable_key" {
  type        = string
  description = "Publishable key (pk_test_... in dev, pk_live_... in prod) of the platform Stripe account - not a secret; returned to tenant websites by GET /site-config"
  sensitive   = false
  default     = ""
  validation {
    condition     = var.stripe_publishable_key == "" || startswith(var.stripe_publishable_key, var.env == "prod" ? "pk_live_" : "pk_test_")
    error_message = "stripe_publishable_key must be pk_live_ in prod and pk_test_ everywhere else."
  }
}

variable "sms_monthly_spend_limit_usd" {
  type        = number
  description = "Account-wide monthly SMS spend limit in USD for this environment's account, alarmed at 80%. Check the current value first (aws sns get-sms-attributes) - a lower value here stops SMS sooner. New AWS accounts have a 1 USD SMS quota; raise it with an AWS support case before setting a higher value. null (default) = the account's SMS settings aren't managed by Terraform"
  sensitive   = false
  default     = null
}

variable "sms_delivery_logging" {
  type        = bool
  description = "SNS SMS delivery status logs in CloudWatch (failures always, successes sampled, 14-day retention) and an alarm on every failed SMS. Adds an IAM role that only SNS can assume, limited to the two delivery log groups. Needs sms_monthly_spend_limit_usd set."
  sensitive   = false
  default     = false
}

variable "sms_delivery_success_sampling_rate" {
  type        = number
  description = "Percent of delivered SMS that also get a log line (0-100). Failures are always logged."
  sensitive   = false
  default     = 0
}

variable "refresh_token_rotation_enabled" {
  description = "Staff app client: rotate refresh tokens on every use. Turn on only after the manage-auth release that uses GetTokensFromRefreshToken is live (docs/COOKIES.md, step 4)."
  type        = bool
  default     = false
}

variable "tenant_data_retention_days" {
  type        = number
  description = "Days an offboarded restaurant's data is kept before tenant-purge deletes it (bookings, orders, menus, layouts, catering requests, marketing, users, menu images). Catering documents and the restaurant's Stripe account are kept."
  sensitive   = false
  default     = 90

  validation {
    condition     = var.tenant_data_retention_days >= 1 && var.tenant_data_retention_days <= 365
    error_message = "tenant_data_retention_days must be between 1 and 365."
  }
}
variable "tenant_purge_schedule" {
  type        = string
  description = "EventBridge Scheduler expression for the tenant-purge sweep (UTC). It only deletes restaurants whose purgeAt has passed, so a missed run just means a later deletion."
  sensitive   = false
  default     = "cron(0 2 * * ? *)"
}

variable "smoke_test_host" {
  type        = string
  description = "Hostname of a restaurant site that always exists in this environment (e.g. test-restaurang-2.dev.booqy.se). The uptime check and the pipelines' smoke tests call GET /site-config?host=<this> and expect 200. Empty = they expect 404 for an unknown host instead, which still proves the API end to end"
  sensitive   = false
  default     = ""
}

# Dev twins (dev only, docs/DEV-TWINS.md): every real customer's twin in dev,
# set up with test data so the customer's site repo (dev branch) has an
# admin to test against.
variable "dev_twin_owner_email" {
  description = "Dev only: the twin's owner login, a Booqy team address; {slug} becomes the customer's slug. Never the restaurant's own email. \"\" = aws+{slug}@ithjalparna.se"
  type        = string
  default     = ""
}

variable "dev_twin_stripe_account_id" {
  description = "Dev only: a fully onboarded Stripe TEST-mode connected account (acct_..., an id, not a secret) every twin takes card guarantees and orders with. \"\" = the twin keeps its own, unfinished account"
  type        = string
  default     = ""
  validation {
    condition     = var.env != "prod" || var.dev_twin_stripe_account_id == ""
    error_message = "dev_twin_stripe_account_id is dev only (the shared Stripe sandbox account); prod restaurants onboard their own live account."
  }
}

variable "lambda_concurrency_quota" {
  type        = number
  description = "This account's Lambda concurrent executions quota (Service Quotas, L-B99A9384). Read it there, do not guess: the concurrency alarm fires at 70% of it."
  sensitive   = false

  validation {
    condition     = var.lambda_concurrency_quota >= 10
    error_message = "lambda_concurrency_quota must be the account's quota, at least 10."
  }
}
