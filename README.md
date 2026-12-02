# infrastructure

Terraform for the multi-tenant restaurant SaaS platform - DynamoDB, Lambda
(container images), API Gateway, Cognito, Step Functions, S3 + CloudFront
(incl. a multi-tenant distribution for restaurant websites), SES,
EventBridge Scheduler, and the Stripe Connect webhook endpoints.

One deployment per environment (dev, production) serves **every** restaurant.
Restaurants are tenants created from the operator app - no fork, no
Terraform change, no deploy per customer:

- [docs/MULTI-TENANCY.md](docs/MULTI-TENANCY.md) - how tenancy, isolation, Stripe Connect and domains work
- [docs/PLATFORM-SETUP.md](docs/PLATFORM-SETUP.md) - one-time setup per environment
- [docs/TENANT-ONBOARDING.md](docs/TENANT-ONBOARDING.md) - adding, upgrading, suspending, offboarding a restaurant
- [docs/handoff/BACKEND.md](docs/handoff/BACKEND.md), [docs/handoff/FRONTEND.md](docs/handoff/FRONTEND.md) - what the application and front-end repos implement against this
- [docs/FINANCE.md](docs/FINANCE.md) - subscription invoicing (Stripe Billing), AWS cost allocation per customer, the finance table and the Finance page
- [docs/RELEASES.md](docs/RELEASES.md) - rollout order, rolling back each layer, re-running a release, where alarms go

## CI/CD

Three workflows under `.github/workflows/`:

- `dev.yml` - triggers on `dev` (push + PR), calls the reusable workflow with `environment: dev`
- `prod.yml` - same for `main` → `prod`
- `reusable_cicd.yml` - the actual pipeline

Environment is picked from the branch; dev and production are **separate AWS
accounts** and, on the Stripe side, the platform Stripe account's sandbox
(dev) vs live mode (production) - selected purely by which API key the pipeline
exports. Restaurants are Connect accounts under it.

- **PR into `dev` or `main`** → fmt / init / validate / plan only, with the plan posted as a comment on the PR. Read-only - this is the review step, and it also exercises the Stripe key.
- **Push to `dev` / merge to `main`** → full apply: ECR repos first (the `-target` list is derived from `config.tf`'s `module "*_ecr"` blocks - nothing to keep in sync by hand), placeholder Lambda images into any empty repo, the full `terraform apply`, then placeholder front-ends into any empty bucket, then the smoke test (`ci/smoke-test.sh`).

Note: production applies the moment a PR merges to `main` - no manual approval
gate in this version.

## Configuration split

| | Where |
|---|---|
| Non-secret platform values | `.github/config/project.env`: OIDC role ARNs, state bucket names, region, no-reply email, GitHub org + repo names |
| Per-environment Terraform values | `dev.tfvars` / `prod.tfvars`: operator emails, alert emails, `platform_domain`, plans (with `price_sek`), default VAT rates, Stripe publishable key, `bot_check_enforced` |
| Secrets | GitHub repo secrets `STRIPE_SECRET_KEY_DEV` / `STRIPE_SECRET_KEY_PROD` (platform Stripe key). Webhook signing secrets are created by Terraform (`payments/stripe`) into Secrets Manager. Set once per environment by hand in Secrets Manager: the Lambdas' Stripe key (`stripe/api-key`), signing provider secret (`catering/signing-provider`) - see docs/PLATFORM-SETUP.md |
| Per-restaurant data | Nowhere in this repo - the tenant table, written by the operator app |

The pipeline authenticates to AWS via OIDC (no long-lived AWS keys
anywhere), assuming the per-account infra role named in `project.env`. The
state bucket, the OIDC provider, and that role are the only resources not
created by this repo - they come from the separate aws-accounts vending
repo, per account, before the first pipeline run.

## Dev twins

Every real customer has a twin in dev with the same name, slug and plan,
filled with fake data only (booqy-console `docs/DEV-TWINS.md`, rules in
BooqyCustomers/site-template `docs/DATA-RULES.md`). Nothing in prod changes:

- `dev-twins.tf`: prod nudges dev when a restaurant finishes Kom igång; dev
  copies the restaurant's public content from prod's public API.
- `config.tf` `dev_twin_function_arns`: the live aliases Booqy Console's
  seeder may invoke as the twin's owner (Kom igång functions plus
  catering-settings, catering-discount-tiers, gift-cards, waitlist and
  events-tickets, since every twin gets all guest features in dev). Empty in
  prod, so the managed policy `dev-platform-tenants-dev-twins` only exists in
  dev.
- `dev.tfvars`: `dev_twin_owner_email` (`aws+{slug}@ithjalparna.se`),
  `dev_twin_stripe_account_id` (the shared Stripe TEST connected account) and
  `mail_outbox = true`, so Booqy Console, Mail outbox, keeps a copy of every
  email and SMS from notification, marketing, google-business and Booqy
  Console (dev sends for real except to fiction recipients; marketing stays
  outbox only; `variables.tf` refuses it in prod). Cognito invitations,
  password resets and verification codes still go out through Cognito's own
  sender (`cognito_invites_via_ses = false`), which reaches any real inbox,
  and so does the booqy.se demo form (demo-request, to Booqy's own address):
  invite only fake addresses in dev.

## Layout

- `config.tf` - root: providers, every module wired together
- `storage/` - DynamoDB tables (each with its access-pattern comments; `dynamodb/tenant` is the control-plane table), ECR repos, S3 buckets, SQS dead-letter queues, Cognito (`cognito` = restaurant users, `cognito-platform` = operators)
- `compute/lambda/` - one module per Lambda function (`pre-token-generation` and the `get-location` public-info handler carry their code here; the rest are images from the application repo)
- `orchestration/tenant-workflows/` - Step Functions: tenant onboarding, custom domain attach/detach, offboarding
- `security/iam/` - one least-privilege role module per Lambda + the GitHub OIDC deploy roles for the app repos
- `security/secrets/` - Secrets Manager secrets (platform Stripe key; catering: signing provider, magic-link key)
- `security/iam/tenant-context/` - the shared read policy every tenant-aware Lambda gets
- `network/` - API Gateway (see `network/api-gateway/ROUTES.md`, generated - run `generate_routes.py` after route changes), CloudFront, SES; `platform-domain/` = Route 53 zone, multi-tenant distribution, SES domain (only when `platform_domain` is set)
- `monitoring/` - SNS alert topics + CloudWatch alarms: dead-letter queues and their replay, SES/SMS guardrails, API Gateway and CloudFront front-door alarms, the 5-minute `uptime-check` Lambda
- `payments/stripe/` - Stripe webhook endpoints as code (per-environment, event lists as variables); `payments/billing/` - the subscription catalog (a Stripe product and monthly price per plan, the VAT rate)
- `ci/` - placeholder Lambda image + front-ends for bootstrap, `lambda-release.sh` and `smoke-test.sh` (sources of truth for the app repos' copies)
- `docs/` - the multi-tenancy docs above, [RESERVATION-PAYMENT-FLOW.md](docs/RESERVATION-PAYMENT-FLOW.md) (card-on-file design), [CATERING-FLOW.md](docs/CATERING-FLOW.md) (catering offer → BankID → payment/invoice contract)
