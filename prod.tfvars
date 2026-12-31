
env = "prod"

# Operators of the SaaS platform (you) - the only accounts that can create,
# suspend and offboard tenants. Separate Cognito pool, MFA required.
platform_operator_emails = [
  "lamo.kouravand@ithjalparna.se",
  "arya.eisa@ithjalparna.se",
]

# Owners (platform_owner group): may change any operator's e-mail in Booqy
# Console. Cognito usernames (the sub), not e-mails; find yours with
# aws cognito-idp admin-get-user --user-pool-id <operator pool> --username <your e-mail>
platform_owner_usernames = ["600c29ac-1081-7019-1813-a8cb80d44eec"]

dlq_replay_interval_minutes = 15 # every 15 minutes - delayed emails and kitchen tickets stay short, well inside the 24h stream-record window

alert_emails = [
  "lamo.kouravand@ithjalparna.se",
  "arya.eisa@ithjalparna.se",
]

# Domain the platform owns. Turns on the restaurang./admin. hostnames,
# the SES sending domain mail.booqy.se and (tenant_sites_enabled below)
# restaurant custom domains (see docs/PLATFORM-SETUP.md, "Platform domain").
# The zone is the one Route 53 created when booqy.se was registered in this
# account - adopted, so the domain's name servers never change.
platform_domain         = "booqy.se"
platform_domain_zone_id = "Z04764661GIIKO8677SYH"

# Both Cognito pools email invitations and password resets through SES from
# mail.booqy.se (verified; SES production access granted), and the reset
# email carries a link. Cognito's built-in sender (verificationemail.com,
# 50 a day) was not reaching staff inboxes, e.g. on ithjalparna.se.
cognito_invites_via_ses = true

# Restaurant websites on each restaurant's own domain (e.g. www.arya.se),
# attached from Booqy Console: the restaurant adds one CNAME, CloudFront
# issues the certificate.
tenant_sites_enabled = true

# Every restaurant also gets <slug>.booqy.se at onboarding, so its site is
# live before (and keeps working after) its own domain is attached (owner's
# decision 2026-10-28; was off). A *.booqy.se CNAME to the connection group:
# every fixed name in the zone (apex, www., restaurang., restaurant.,
# admin., mail., dev.) has its own records, and those names are reserved
# slugs, so the wildcard never captures them. Adds the same
# cloudfront:CreateDistributionTenant / GetDistributionTenant statement to
# the onboarding role that dev has had since 2026-10-20 (owner-approved).
tenant_subdomains_enabled = true

# dev.booqy.se is answered by the dev account's zone (Z0571042RSRT4D1DDZ1L).
# The NS record was created by hand first so dev could go live before prod;
# Terraform adopts it (allow_overwrite).
platform_subdomain_delegations = {
  dev = [
    "ns-1903.awsdns-45.co.uk",
    "ns-1430.awsdns-50.org",
    "ns-45.awsdns-05.com",
    "ns-981.awsdns-58.net",
  ]
  # Test sites (dev account, test-sites.tf): test.booqy.se and
  # test-dev.booqy.se. Uncomment with the 4 name servers each from the dev
  # apply's outputs test_sites_main_name_servers / test_sites_dev_name_servers
  # (rollout step 2), then the owner merges to main; or add the two NS
  # records by hand in the booqy.se zone first (adopted, allow_overwrite).
  test = [
    "ns-975.awsdns-57.net",
    "ns-1639.awsdns-12.co.uk",
    "ns-1530.awsdns-63.org",
    "ns-197.awsdns-24.com",
  ]
  test-dev = [
    "ns-195.awsdns-24.com",
    "ns-944.awsdns-54.net",
    "ns-1972.awsdns-54.co.uk",
    "ns-1386.awsdns-45.org",
  ]
}

# Public keys handed to restaurant websites by GET /site-config - not
# secrets (see docs/PLATFORM-SETUP.md).
# Live publishable key of the platform account (IT Hjälparna Nordic AB,
# acct_1U4OrzHzsSv44yFH), set 2026-11-17.
stripe_publishable_key = "pk_live_51U4OrzHzsSv44yFH9URokQcvXUL9JpxZvpG0xaoAphtM8iXQY2PH5p91geUzL57bHcqiKKDgVvVuNWItrJEahEl7004z8NIhOZ"

# Bot check on the restaurant sites' form posts (AWS WAF, network/waf-sites).
# The WAF runs on every site's /api/* already; this makes the API refuse
# guest form posts that did not come through it. On since 2026-11-18: the
# only live prod site (Anar) runs site-kit 0.3.0 with the WAF client. A new
# site must use site-kit 0.3.0 or later (site-template does).
bot_check_enforced = true

# Monthly prices (SEK, excluding VAT, SMS included), invoiced in advance on
# the 1st for that calendar month (the first month pro rata from the start
# day) through Stripe on the platform account (live mode). Plan ids stay
# starter/growth (tenants reference them); names: Bas, Plus, Pro (since
# 2026-12-17). smsPerMonth = guest SMS per calendar month: over it the guest
# gets the message by e-mail. metaAds, socialPosting, googleBusiness,
# accountingSync and phoneAgent run as simulators and stay false until they
# go live. A changed price applies to customers on the plan's price from the
# next month (the daily task records it); a customer's own price in Booqy
# Console is not affected.
plans = {
  starter = {
    name          = "Bas"
    max_locations = 1
    features = {
      reservations = true, ordering = true, catering = false, marketing = false,
      metaAds      = false, guestCrm = false, googleBusiness = false, giftCards = true,
      waitlist     = false, socialPosting = false, personalliggare = true, accountingSync = false,
      dishMargin   = false, events = false, phoneAgent = false,
    }
    price_sek = 1995
    limits    = { smsPerMonth = 600, phoneAgentMinutesPerMonth = 0 }
  }
  plus = {
    name          = "Plus"
    max_locations = 2
    features = {
      reservations = true, ordering = true, catering = true, marketing = true,
      metaAds      = false, guestCrm = true, googleBusiness = false, giftCards = true,
      waitlist     = true, socialPosting = false, personalliggare = true, accountingSync = false,
      dishMargin   = true, events = true, phoneAgent = false,
    }
    price_sek = 4695
    limits    = { smsPerMonth = 1500, phoneAgentMinutesPerMonth = 0 }
  }
  growth = {
    name          = "Pro"
    max_locations = 3
    features = {
      reservations = true, ordering = true, catering = true, marketing = true,
      metaAds      = false, guestCrm = true, googleBusiness = false, giftCards = true,
      waitlist     = true, socialPosting = false, personalliggare = true, accountingSync = false,
      dishMargin   = true, events = true, phoneAgent = false,
    }
    price_sek = 4995
    limits    = { smsPerMonth = 2500, phoneAgentMinutesPerMonth = 300 }
  }
}

# VAT rates created on every new restaurant's Stripe account - set once an
# accountant has confirmed them.
# default_tax_rates = {
#   food = { display_name = "Moms", percentage = 12, inclusive = true }
# }

# Offboarded restaurants: data deleted 90 days after offboarding, checked
# nightly at 02:00 UTC.
tenant_data_retention_days = 90
tenant_purge_schedule      = "cron(0 2 * * ? *)"

# A live prod restaurant with a deployed site repo: anar (test-release was
# deleted 2026-11-17, checked 2026-11-18). The uptime check and the smoke
# tests load its site through
# the tenant-sites path and expect GET /site-config to answer 200. Never
# offboard it while this is set; unset, they load the shared customer
# build and expect a 404 for an unknown host instead.
smoke_test_host = "anar.booqy.se"

# Guest data retention (privacy-variables.tf). The job only logs counts per
# data type until this is set to false, after the owner has checked them.
# Periods: var.data_retention (defaults: bookings 395 days, contact details
# 24 months, cancelled quotes 12 months, receipts 7 years, suppression 36 months).
data_retention_dry_run = true

# DMARC aggregate reports (privacy-variables.tf). Empty until a mailbox exists:
# reports to an address nobody reads are lost.
dmarc_report_address = ""

# Mail policy of the bare domain: "monitor" (DMARC p=none) or "locked" (DMARC
# p=reject and SPF -all). mail.<domain> has its own records either way.
apex_mail_policy = "monitor"

# Every TXT value on booqy.se: Terraform writes the whole record.
apex_txt_records = [
  "google-site-verification=q0Z4aTeyW0qj7U2Ki5kLmwGe7ogtJInIOxKWPpuc3Oo",
  "google-site-verification=lK9fVXIOYMZbZS9vjPrWB9JE9xsjC9f8k09xNOrcpBg", # Google Workspace
  "v=spf1 include:_spf.google.com ~all",
]

# Staff mailboxes @booqy.se: Google Workspace, with the public DKIM key from
# Google Admin (Gmail, Authenticate email).
apex_mx_records  = ["1 smtp.google.com"]
apex_google_dkim = "v=DKIM1; k=rsa; p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAv8dHkavhZjoR+uWpq8/RnvaIKVSc2TLeZ8iXLBEcX80fvayguPr9PZSr5IQHFBVoblBNYYLl7+c56yn9z755n7LxvZyixXVB4o2sa5gM4qVDDETlV1HDM9GmtxxmAfl1Tl7ngClPU7QsimytK4EbO8ldq1Jdm46235/xmFqI7ku0Nkq5vP628BQ5/SfdV4iqwuQGbtiHZ3rtQZ7OnyP6Mjoh0XK1fxGaypTaOzFuoPpvhj96cesojjhotlPEQpTw4IUYbKoYXHdslwwLGsP9WBvi58kFt3RfGS1huodo86VdBfL+5XUMG8Gt5kQQxhWb6eocAdNyZKi5Ou1C2GV6MwIDAQAB"

# Restaurant websites, one private repo site-<slug> per customer (sites.tf,
# docs/CUSTOMER-SITE-RUNBOOK.md). Off until the "Booqy Sites" GitHub App's
# key is stored by hand in this secret (JSON {"app_id", "private_key"}):
# uncomment, push, and new customers get their repo at onboarding.
github_app_sites_secret_name = "booqy/prod/github-app-sites"
# Site repos live in their own org (App "Booqy Customer Sites"), apart
# from the platform repos in var.github_org.
site_github_org = "BooqyCustomers"
# Its numeric id: site-repo writes a deploy role trust only for a repo this
# org owns, by login AND id (prod never writes one for BooqyCustomersDev).
site_github_org_id = "356944191"
# Every restaurant domain is served from its own site repo (sites/<tenantId>/)
# instead of the shared customer-front-end build. On 2026-11-16 the only
# domain (test-release) had a deployed site; a new domain gets its repo at
# onboarding.
per_tenant_sites = true
# A site repo is born in the prod console, which also sets up its dev side
# through the dev account's booqy-sites-prod-link role (sites/main.tf).
site_link_dev_account_id = "877653167825"

# The account's monthly SMS spend limit (USD), alarmed at 80%. AWS raised
# this account's SMS quota to 50 USD and moved it out of the SMS sandbox
# (support case, 2026-10-27). Ask for more once usage passes half of it.
sms_monthly_spend_limit_usd = 50

# AI phone agent brain (owner 2026-11-13): Claude Haiku 5.5, as in dev. The
# clients stay simulators (the feature is off in every plan) until go-live.
phone_agent_model_id = "eu.anthropic.claude-haiku-5-5"

# Fråga Booqy / Ask Booqy (owner 2026-11-16): on in prod with Claude Haiku 5.5
# on Bedrock through the EU inference profile, as in dev. Cost caps
# (help_assistant_monthly_answers) keep it near USD 6 a month; past a cap,
# answers come from the help texts alone. Off at runtime without a deploy:
# PLATFORM#HELP_ASSISTANT/SETTINGS {enabled: false} on the tenant table.
help_assistant_enabled        = true
help_assistant_bedrock_client = "real"
help_assistant_model_id       = "eu.anthropic.claude-haiku-5-5"

# The seller on every invoice (not secret): Booqy is a product of IT Hjälparna
# Nordic AB, so the AB is the legal seller; the invoice lines say "Booqy".
# Registered for VAT and F-skatt, säte Finspång (Bolagsverket and Skatteverket
# via allabolag.se, 2026-11-16). Without name, address, org_number and
# vat_number prod invoices nothing (check billing_seller_prod in config.tf).
billing_seller = {
  name       = "IT Hjälparna Nordic AB"
  address    = "Vallmovägen 9, 612 46 Finspång"
  org_number = "559594-8810"
  vat_number = "SE559594881001"
  seat       = "Finspång"
  f_skatt    = true
}

# Google Business Profile (feature D): simulator until the owner releases it
# (prod refuses the simulator at runtime, so the feature stays off). "real"
# here also needs google_business_prod_released = true, or the plan fails.
google_business_client = "simulator"

# Site languages (site-translate/): Amazon Translate budgets, new characters only
# (glossary and cache hits never count). 500,000 per restaurant is about 7.50 USD
# per 30 days. To raise a cap: change the number here and push to dev, then
# merge to main (CI applies it and releases the function's new configuration).
site_translate_ip_requests_per_5min = 120
site_translate_ip_chars_per_hour    = 200000
site_translate_tenant_chars_per_30d = 500000
site_translate_global_chars_per_30d = 5000000

# AWS invoices (exact SEK, whole Organization) for the AWS costs page in
# Booqy Console: only the management account (388343452097) lists all of
# them, so finance-rollup assumes its booqy-invoice-reader role (list
# invoice summaries only, defined in the aws-accounts repo).
aws_invoice_account_id = "388343452097"
aws_invoice_role_arn   = "arn:aws:iam::388343452097:role/booqy-invoice-reader"

# Lambda concurrent executions of this account (Service Quotas, read
# 2026-12-25; 10 of them are reserved). Update it when AWS raises the quota.
lambda_concurrency_quota = 1001
