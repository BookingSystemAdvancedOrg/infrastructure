# Platform setup (once per environment)

What you do **once** for dev and once for production so that adding a restaurant
afterwards is code-less (`docs/TENANT-ONBOARDING.md`). Architecture:
`docs/MULTI-TENANCY.md`.

Steps 1, 2 and 5 involve third-party waiting periods - start them first.

---

## 1. Stripe platform account + Connect (start first)

Your company has **one** Stripe account - the platform. Every restaurant
gets its own connected account under it, created by the onboarding
workflow. You never handle a restaurant's keys.

- [ ] Your company's Stripe account: complete business verification.
- [ ] **Connect → Get started**: choose "platform/marketplace", complete
      the platform profile (live mode requires it before connected
      accounts can be created). Connected accounts are created with
      Accounts v2 settings equivalent to *Standard* (`dashboard: full`,
      `fees_collector: stripe`, `losses_collector: stripe`): the restaurant has
      the full Stripe dashboard, pays Stripe's fees, and Stripe handles
      its losses and KYC.
- [ ] Settings → Connect → Branding: name, icon, colour - shown on the
      onboarding pages restaurants fill in.
- [ ] Accounts are created with **Accounts v2** (`POST /v2/core/accounts`):
      Stripe refuses v1 account creation for new Connect platforms. Leave
      "Accounts v1 support" (Settings → Developers → API policies) **off**.
- [ ] Sandbox (dev) and live (production) are separate: repeat the Connect
      setup in the sandbox.
- [ ] Keys - per environment (sandbox for dev, live for production):

| Key | Where | Needs |
|---|---|---|
| Pipeline key (`rk_...` or `sk_...`) | GitHub secrets `STRIPE_SECRET_KEY_DEV` / `STRIPE_SECRET_KEY_PROD` | Webhook Endpoints: Write, Connect → Accounts: Write (v1 + v2), Tax Rates: Write, Products: Write, Prices: Write (the subscription catalog, payments/billing). Used by Terraform (webhook endpoints), the onboarding workflow (creating connected accounts + their VAT rates) and to seed the Lambda secret on first apply. |
| Lambda key (`rk_...`) | Secrets Manager `<env->stripe/api-key` as `{"apiKey":"rk_..."}` | Checkout Sessions, PaymentIntents, SetupIntents, Customers, Subscriptions, Invoices, Invoice items, Credit notes, Refunds, Charges, Payment Methods, Payment Method Domains, Tax IDs, Tax Rates: Write; Account Links: Write (v2); Accounts: Read (never Write: the key sits in guest-facing Lambdas, and account write would let them change or close any restaurant's account). Replace the seeded pipeline key after the first apply - Terraform never overwrites it. |
| Publishable key (`pk_...`) | `stripe_publishable_key` in `dev.tfvars` / `prod.tfvars` | Not secret. Websites get it from `GET /site-config`. |

  ```
  aws secretsmanager put-secret-value --secret-id dev-stripe/api-key \
    --secret-string '{"apiKey":"rk_test_..."}'      # production: stripe/api-key
  ```

  If a restricted key gets permission errors on a Connect call, the
  Dashboard's error names the missing permission - add it, or use the
  account's secret key for the pipeline.

- [ ] Payment methods (ordering, catering, gift cards, tickets, card
      guarantee): the site's Payment Element offers card (Apple Pay and
      Google Pay ride on it), Swish and Klarna, of those what each
      restaurant's account has active. Card, Swish and Klarna are meant to
      be on for every restaurant (owner 2026-11-24). Booqy does not request
      Swish or Klarna through the API: the onboarding workflow requests
      `card_payments` only (one refused capability would fail the whole
      create), and the Lambda key stays read only on accounts. The setting
      below makes Stripe request them. Stripe may still need the restaurant
      to activate a method or accept its terms (Swish's terms with their
      factoring addendum; Klarna's rules; both are for consumers, not B2B),
      and leaves a method out for an ineligible account. Apple Pay and
      Google Pay need the site's hosts registered on the restaurant's
      account: the Lambdas do it (Payment Method Domains: Write on the
      Lambda key). PayPal is not available: Stripe offers it to Connect
      platforms only for destination charges by approved marketplaces,
      Booqy uses direct charges. Stripe's fees per method (Sweden,
      2026-11): cards from 1.5 % + 1.80 kr, Swish 1 % + 3 kr (max 7 kr),
      Klarna 2.99 % + 4 kr; the restaurant pays them (fees_collector
      stripe).
- [ ] Once per environment, in the Stripe Dashboard (no API for this):
      Settings → Connect → Payment methods → "For your connected
      accounts", default configuration: Cards, Apple Pay, Google Pay,
      Swish and Klarna "On by default" (the checkouts use dynamic payment
      methods, so a method has to be on there anyway). Stripe then
      requests the capability for every eligible account that has met its
      requirements, existing ones included, and for a new account at
      creation when it adds no new requirements
      (docs.stripe.com/connect/payment-methods). If Stripe does not offer
      "On by default" for one of them, it is a method each account has to
      switch on itself: note which and tell the restaurants (Swish is
      marked preview on Stripe's docs, docs.stripe.com/payments/swish).
- [ ] Then check, per environment: expand Swish and Klarna on the same
      page and read the account counts (Missing info, Ineligible,
      Eligible, Enabled; "Download account list" for the CSV). An account
      still missing one: request it on that account in the Dashboard
      (Connected accounts → the account → capabilities), or have the
      restaurant turn it on in its own Settings → Payment methods. A dev
      (sandbox) payment showing Swish does not prove a live account has it
      active: sandboxes might not enforce capabilities.
- [ ] Webhooks: nothing to do. Terraform creates the Connect endpoints
      (reservation, order, catering, `platform_connect`) and the platform
      billing endpoint with their signing secrets in Secrets Manager.
- [ ] VAT rates every restaurant gets (the catering flow needs them):
      once an accountant has confirmed them, set in both tfvars

  ```hcl
  default_tax_rates = {
    food = { display_name = "Moms", percentage = 12, inclusive = true }
  }
  ```

  Tenants onboarded before that: **Re-run provisioning** on their page in
  the operator app creates the missing rates.

## 2. SES (start early - the production account needs SES production access)

- [ ] Before a platform domain exists, mail goes from
      `NO_REPLY_EMAIL_ADDRESS` (`project.env`) - verify it in SES in both
      accounts.
- [ ] Production: request SES **production access** (sandbox only sends to
      verified recipients; ~24 h).
- [ ] Once the platform domain is live (§3) Terraform creates the
      `mail.<platform domain>` identity with DKIM, MAIL FROM and DMARC;
      sending switches to `noreply@mail.<platform domain>` automatically.
- [ ] Then set `cognito_invites_via_ses = true` in tfvars (once the
      sending domain is verified): both Cognito pools - restaurant owners/staff and you, the
      operators - email through SES (Cognito's own sender is capped at 50
      emails/day), and "Glömt lösenordet?" / "Forgot your password?" email
      a **link** to the app's reset page (custom message triggers,
      `compute/lambda/cognito-custom-message`). Without it the reset email
      shows a 6-digit code instead, which both apps also take. The first
      apply needs `iam:CreateServiceLinkedRole` (Cognito's SES email role);
      if the deploy role lacks it, run once:
      `aws iam create-service-linked-role --aws-service-name email.cognito-idp.amazonaws.com`.
      While an account's SES is in the sandbox, Cognito's emails only reach
      verified addresses and addresses on the verified sender domain.
- [ ] Once per environment: mark the existing restaurant users' emails
      verified - Cognito only sends a reset to a verified address, and
      staff invited before this release weren't marked (owners were).
      New invitations and email changes are marked automatically:
      ```bash
      POOL_ID=$(aws cognito-idp list-user-pools --region eu-north-1 --max-results 60 --query "UserPools[?Name=='<env->staff-user-pool'].Id | [0]" --output text)
      for U in $(aws cognito-idp list-users --region eu-north-1 --user-pool-id "$POOL_ID" --query "Users[].Username" --output text); do aws cognito-idp admin-update-user-attributes --region eu-north-1 --user-pool-id "$POOL_ID" --username "$U" --user-attributes Name=email_verified,Value=true; done
      ```
      (`dev-staff-user-pool` in dev, `staff-user-pool` in prod.)
- [ ] **SMS** (guest confirmations/reminders, when a restaurant turns SMS
      on): new accounts are in the SNS SMS sandbox and have a 1 USD/month
      SMS quota. Production: request SMS production access and a higher monthly
      quota (support case), then set `sms_monthly_spend_limit_usd` in
      prod.tfvars - Terraform sets the account's spend limit and alarms at
      80 % of it. Check the current limit first
      (`aws sns get-sms-attributes --region eu-north-1`): a lower value in
      tfvars stops SMS sooner. Unset (production today), the account's SMS
      settings are left alone and there is no spend alarm. SMS only go to
      Nordic numbers (+46, +45, +47, +358, +354); everyone else gets the
      email only.
      Food orders always send SMS (confirmation, "ready to collect") -
      not only when a restaurant turns booking SMS on. While dev is in
      the SMS sandbox, verify each test phone number first (it gets a
      one-time code):
      ```bash
      aws sns create-sms-sandbox-phone-number --region eu-north-1 --phone-number +46701234567 --language-code en-GB
      aws sns verify-sms-sandbox-phone-number --region eu-north-1 --phone-number +46701234567 --one-time-password 123456
      ```
- [ ] **Dev mail outbox** (on in dev; since 2026-12-02 dev sends email and
      SMS for real except to fiction recipients, the outbox is a copy): with
      `mail_outbox = true` in dev.tfvars the notification Lambda saves
      a best-effort copy of every email and SMS to a private S3 bucket
      (`dev-mail-outbox-<account>`). While SES is in the sandbox, real
      email only reaches verified addresses. Read them in Booqy Console → **Mail outbox** (HTML, text and
      every link in the message). Kept 30 days; can't be turned on in production
      (variable validation). The marketing, google-business and
      Booqy Console senders save to the same outbox while it is on.
      Cognito invitations and password resets do not: they still go out
      through Cognito's own sender and reach real inboxes.
- [ ] SES and SMS alarms (bounce rate, complaint rate, SMS spend) mail
      `alert_emails` - confirm the subscription email once.

## 3. Platform domain (when decided)

Everything domain-related is off while `platform_domain` is empty - the
apps run on `*.cloudfront.net` and restaurants have no website URL yet.

- [ ] Buy/choose the domain (e.g. `bokning.example.se`) - a subdomain of a
      domain you own works too.
- [ ] Set `platform_domain = "bokning.example.se"` in the tfvars of the
      environment (dev typically uses a sub-zone, e.g. `dev.bokning.example.se`).
- [ ] Apply. The apply waits on certificate validation, so **delegate
      right away**: put the four `platform_domain_name_servers` output
      values as NS records at the registrar (or as an NS record in the
      parent zone for a subdomain). If the apply times out before
      delegation propagates, re-run it.
- [ ] Result: `app.<domain>` (restaurant admin), `ops.<domain>` (operator
      app), `<slug>.<domain>` per restaurant, custom domains via
      `tenant_domain_cname_target`, SES on `mail.<domain>`.
- [ ] Restaurants onboarded **before** the domain existed: **Re-run
      provisioning** on their page in the operator app gives them their
      `<slug>.<domain>` subdomain and placeholder site.

## 4. Operators

- [ ] Operators are managed in Booqy Console (Operators): add, disable,
      delete. Each new one gets an email with a temporary password; first
      sign-in: new password + authenticator app (MFA is mandatory).
- [ ] A new environment's first operator: create it once by hand in the
      operator pool (e-mail as username, verified) and add it to
      `platform_admin`. `platform_operator_emails` is only the record of
      that bootstrap; Terraform no longer manages operator accounts.
- [ ] `platform_owner_usernames` in tfvars: the Cognito usernames (sub) of
      the owners, who may change any operator's e-mail in the console.

## 5. Catering third parties

- [ ] **BankID signing** (catering offers) - the secret
      `<env->catering/signing-provider` picks the provider
      (application `shared/bankid.py`, `shared/signing.py`). **Chosen
      provider: Scrive** (2026-10-28, `shared/signing_scrive.py`):
  - **Scrive** (testbed in dev, production in prod). In Scrive (testbed:
    api-testbed.scrive.com) open Account, Integrations (API), and create
    personal access credentials: four values (client credentials
    identifier and secret, token credentials identifier and secret).
    Store them without them landing in the shell history:
    ```bash
    python3 -c 'import getpass,json;f=lambda n:getpass.getpass(n+": ");print(json.dumps({"provider":"scrive","baseUrl":input("baseUrl (https://api-testbed.scrive.com or https://scrive.com): ").strip(),"apiToken":f("client credentials identifier"),"apiSecret":f("client credentials secret"),"accessToken":f("token credentials identifier"),"accessSecret":f("token credentials secret")}))' > signing.json
    aws secretsmanager put-secret-value --region eu-north-1 --secret-id dev-catering/signing-provider --secret-string file://signing.json
    rm signing.json
    ```
    The Lambdas cache the secret for 5 minutes. Prod refuses the testbed
    URL. Until Scrive has switched on Swedish BankID for the account
    (their API log says `authentication_to_sign_method_disabled`), dev
    can add `"signMethod": "standard"` to the secret (in the console:
    Retrieve secret value, Edit, Plaintext) so both parties sign with a
    click; remove it once BankID works. Prod refuses it. Prod: the same with `catering/signing-provider` and
    `https://scrive.com`, only after the dev end-to-end test.
  - **Quick dev test, no BankID at all** - the simulator (refused in
    production): signs as "Test Testsson" on the second status poll:
    `aws secretsmanager put-secret-value --region eu-north-1 --secret-id dev-catering/signing-provider --secret-string '{"provider":"simulator"}'`
  - **BankID test environment** (real BankID app in test mode): download
    BankID's public test RP certificate (`FPTestcert5_*.p12`, password
    `qwerty123`) and the test CA (`appapi2.test.bankid.com` server root)
    from bankid.com/utvecklare, convert and store:
    ```bash
    openssl pkcs12 -in FPTestcert5_20240610.p12 -passin pass:qwerty123 -nokeys -clcerts -out cert.pem -legacy
    openssl pkcs12 -in FPTestcert5_20240610.p12 -passin pass:qwerty123 -nocerts -nodes -out key.pem -legacy
    python3 -c 'import json;print(json.dumps({"provider":"bankid","environment":"test","certPem":open("cert.pem").read(),"keyPem":open("key.pem").read(),"caPem":open("ca.pem").read()}))' > signing.json
    aws secretsmanager put-secret-value --region eu-north-1 --secret-id dev-catering/signing-provider --secret-string file://signing.json
    rm cert.pem key.pem signing.json
    ```
    Then get a test BankID: the BankID app in test mode + a test
    identity from demo.bankid.com.
  - **Production**: BankID's rules don't allow one company's relying-party
    agreement to sign on behalf of other companies (the guest signs with
    *the restaurant*). Either a licensed signing provider (Idura / Scrive /
    Signicat - add it as a provider in `shared/bankid.py`) or written
    approval from your bank (SEB) for the platform setup, then
    `{"provider":"bankid","environment":"prod",...}` with the production
    certificate.
- [ ] **Bot check on the restaurant sites** (AWS WAF): the web ACL is
      created by Terraform (network/waf-sites) on the sites' CloudFront,
      nothing to set by hand, no per-domain list. The sites send their
      form posts to `/api/*` on their own domain, where the WAF runs, and
      the API gets them with the `x-booqy-waf` header. Once every live
      site runs the new site-kit (sites rebuilt), set
      `bot_check_enforced = true` in that environment's tfvars: the API
      then refuses guest form posts that did not come through the WAF.

## 6. Repos and pipelines

- [ ] Push the Booqy Console repo (operator console: web app + the
      platform-tenants Lambda) to the GitHub org under exactly that name
      (the deploy role trusts it) and set its GitHub environment variables
      (Booqy Console README).
- [ ] Create the website template repo (e.g. `site-template`, marked as a
      GitHub template). Site repos must match `tenant_site_repo_pattern`
      (`site-*`).
- [ ] Push to `dev` → the pipeline applies, deploys placeholders. Merge
      to `main` for production.

## 7. Subscriptions and the Finance page

- [ ] Set the plan prices (`plans.<id>.price_sek`, SEK per month excluding
      VAT) in `dev.tfvars` and `prod.tfvars`; the defaults are
      placeholders. Apply: Terraform creates the 25 % VAT rate (and a
      catalog product and price per plan) in the platform account
      (sandbox for dev, live for production) and writes the prices on the
      plan rows. Customers are invoiced in advance on the 1st for the
      calendar month (`billing_invoicing_schedule`), the first month pro
      rata; SMS are included in the price. Fill in `billing_seller`.
- [ ] Stripe Dashboard, per mode (test first): Billing, Settings: Smart
      Retries on for invoices, failed-payment emails to the customer,
      invoice numbering per account (sequential), public business details.
      Booqy's own reminders replace Stripe's reminder emails. See
      docs/FINANCE.md §6.
- [ ] AWS: open Cost Explorer once in each account to enable it; the
      nightly `finance-rollup` reads it from the next day. Until then the
      Finance page shows a warning and cost 0.
- [ ] Late payments: the customer terms must state 30 days payment,
      förseningsavgift 450 kr and dröjsmålsränta referensränta + 8 %
      (the tfvars defaults `billing_late_fee_sek`,
      `billing_late_fee_after_days`, `billing_reference_rate_pct`,
      `billing_interest_margin_pct`, `billing_reminder_interval_days`).
      Set the current Riksbank reference rate and update it each
      1 January and 1 July.
- [ ] The pipeline key (`STRIPE_SECRET_KEY_*`) needs Products: Write,
      Prices: Write and Tax Rates: Write for the catalog; the Lambda key
      (`stripe/api-key`) needs Customers, Invoices, Invoice Items,
      Payment Methods, Checkout Sessions, Tax IDs: Write and, until the
      last first-version subscription is migrated, Subscriptions: Write
      (platform-tenants) - add them in the Dashboard if a restricted key
      is used.

## 8. Smoke test (dev, then production)

- [ ] Sign in to the operator app; create a test tenant with your own
      email as owner → status `active` within a minute.
- [ ] Sign in to the admin app as that owner; Settings → Payments →
      complete Stripe test onboarding (sandbox: use the test data Stripe
      pre-fills) → "Online payments active".
- [ ] Create a location; second location is refused on a 1-location plan;
      change the plan in the operator app → allowed immediately.
- [ ] Order end-to-end on the tenant site (`4242 4242 4242 4242`) - the
      payment appears in the **connected** account's dashboard.
- [ ] Create a second tenant; with tenant A's token, call tenant B's
      location ids → 404.
- [ ] Suspend tenant A → its users are signed out, its site's
      `/site-config` returns 404. Resume.
- [ ] All `*-dlq` queues empty; no `tenant-*-timed-out` alarm.
