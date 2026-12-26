# Releases: rollout, rollback, re-run, alarms

One page for the day something goes wrong. Nothing in a release needs a
manual approval: merging `dev` to `main` deploys production, the guards
below catch a bad release, and every rollback is one workflow run.

## Rollout order

| # | Repo | Pipeline does | Guard |
|---|---|---|---|
| 1 | `infrastructure` | PR: fmt, validate, plan **posted as a PR comment**. Merge: apply, then a CodeDeploy release of every Lambda whose configuration changed, then the smoke test | Plan comment, Lambda alarms, smoke test |
| 2 | `application` | Tests, image per function, blue/green release of every function (production: 10% for 5 minutes), smoke test | Lambda alarms roll back on their own, smoke test |
| 3 | `admin-front-end`, `customer-front-end`, `booqy-console` | Lint, tests, build, `s3 sync`, invalidation (console: also the API Lambda release), smoke test | Smoke test, CloudFront alarms, bucket versioning |

Same order from `dev` to `main`. Wait for each pipeline to finish before
merging the next; a failed smoke test means stop and roll back that layer.

**Smoke test** (`ci/smoke-test.sh`, a copy in each repo's `scripts/`):
`GET /site-config` answers (200 for `smoke_test_host`, 404 for an unknown
host while no permanent test restaurant exists), and the customer site,
admin app and console each serve their app shell and script bundle. Retries
for 90 seconds (invalidation), then fails the job and emails the alerts
topic. Success sends nothing. Values live in each repo's
`.github/config/project.env` (`SMOKE_*`) and in `smoke_test` (Terraform output).

## Rolling back

### Lambda (application, booqy-console API)

- **During the canary** nothing to do: the error alarm on the function's
  live alias, or the account-wide `lambda-throttles` alarm (every function but
  `site-translate`, which has its own), moves traffic back
  and emails "ROLLED BACK".
- **After the release:** `Actions -> Redeploy a commit` in the repo, branch
  `main` (production) or `dev`, the SHA of the last green run. It rebuilds
  that commit and releases every function through the same canary.
- **One function, no rebuild:** `lambda-release.sh --to-version N`
  (booqy-console: `Actions -> Rollback`, which finds N itself). N is in the
  last successful CodeDeploy deployment's description, `v<from> -> v<to>`.

### Frontends (admin app, customer site, console web)

`Actions -> Redeploy a commit`, branch `main` or `dev`, environment, the SHA
of the last green run. The commit must be on that branch; the run builds,
deploys and smoke tests it like a normal push. The asset buckets are
versioned: everything a deploy overwrote or deleted stays for 30 days as
noncurrent versions, so a redeploy is a no-risk rollback (and, as a last
resort, `aws s3api list-object-versions` + `copy-object` with the
`--copy-source ...?versionId=` of `index.html` and its assets restores a
build by hand).

### Terraform

Never apply by hand. `git revert <merge commit>` on `dev`, open the PR to
`main`, read the plan comment, merge. A revert that destroys data (a
table, a bucket with content) is not a rollback, it is a new change: read
the plan.

**Renames and new `count`:** CI first applies the ECR repositories alone
(`-target`), and Terraform refuses a targeted apply while any resource has a
moved address (`count` or `for_each` added to an existing resource, a rename, a
`moved` block). Until the owner has applied
`github-patches/infrastructure-ecr-only-when-new.patch` (next to the repos),
give such a resource a new name instead.

State is in S3 with a lock file; a run that died mid-apply leaves no lock
behind (`use_lockfile`), re-run it.

## Re-running a release

- **Failed run:** `Actions -> the run -> Re-run failed jobs`. Releases of
  one environment never overlap (concurrency groups); `lambda-release.sh`
  waits for a deployment that is still shifting and skips functions already
  on the new version, so a re-run is safe at any point.
- **Infrastructure "Release Lambda configuration changes" failed:** re-run
  the job; `$LATEST` already has the configuration, the re-run only moves
  the alias.
- **Nothing to re-run but the environment is wrong:** redeploy the last
  good commit (above) rather than pushing a fix under pressure.

## Where alarms go

Two SNS topics per environment, both emailing `alert_emails`
(`dev.tfvars` / `prod.tfvars`); every address confirms each topic once.

| Topic | Region | Fires on |
|---|---|---|
| `platform-alerts` (`dev-platform-alerts`) | eu-north-1 | Lambda release rollbacks and failed releases, failed smoke tests, DLQ stuck, the replay failing in 2 of 3 intervals or unable to email about a message it gave up on, SES bounce/complaint rate, SMS spend, API 5xx rate (> 5%, at least 5 errors in 5 min), a booking or order route answering 5xx (2 per 5 min, 10 of 15 min), 1,500 refused (4xx) logins, refreshes, bookings and orders in 5 min, API p99 latency (> 5 s with at least 5 requests that slow per 5 min, 10 of 15 min), uptime check (customer site, public customer distribution when `smoke_test_host` is set, admin app, `/site-config` failing 2 of 3 runs), the uptime check Lambda erroring, a failed email or SMS (notification), logins or account emails failing (Cognito triggers), a demo request that was not emailed, a campaign failing 3 times in 10 min, a discount code used by two paid orders, a booking or order marketing-sync dropped, a payment without its order, ticket or gift card, a Stripe key that is refused, campaigns held back by the SES quota, SMS stopped by the monthly limit, a stream reader lagging behind (notification 2 min, catering-lifecycle 10 min, marketing-sync 60 min), a Stripe webhook answering 5xx in 2 separate 15 min windows within 6 h, a failed scheduled job (booking reminders: 2 of 3 runs), a scheduled job that has not run (15 min for the uptime check and campaigns, 45 min for booking reminders, 3 intervals for the replay, 27 hours for the daily jobs), Lambda above 70% of the account's concurrency quota (3 of 5 min), kitchen printers above 70% of their request limit (5 min), an unexpected error in the accounting export, BankID failing (3 lost polls in 5 min, or one failed start or refused certificate). No email when an alarm recovers or is created: see the alarm state in CloudWatch |
| `platform-alerts-us-east-1` | us-east-1 | CloudFront 5xx rate (> 5% with at least 20 requests, 10 min) on the admin, customer and tenant-sites distributions. CloudFront metrics only exist in us-east-1 and an alarm can only notify a topic in its own region. An emptied bucket answers 403/404, not 5xx: the uptime check and the smoke test see that |

Where to look when one arrives: CloudWatch Alarms in eu-north-1 (CloudFront:
us-east-1), CodeDeploy deployments (`lambda-releases` app), the
`uptime-check` Lambda's log (status and body of each failed request), the
GitHub Actions run linked in the email.

Which API route fails: CloudWatch Logs Insights, saved query
`api/errors by route, last hour` (`dev-api/...` in dev), over the API's access
log (`/aws/apigateway/bsa-api`, 14 days). It has the route, status, latency and
error of each request, never the path, query, address or headers.

If a `*-iterator-age` alarm fires because of GetRecords throttling (nothing
failing in the function's logs), move guest-crm-sync and marketing-sync behind
one stream reader with SQS.

Three queues keep failed work for a person and are never replayed:
`notification-failed-notices-dlq` (emails and SMS to guests),
`marketing-sync-failed-events-dlq` (bounces and spam complaints) and
`marketing-sync-dropped-records-dlq` (pointers to bookings and paid orders
missing from the marketing figures; the stream records behind them last 24
hours), `dev-` in front in dev. Their alarm emails carry no message content.
The messages in the first two do hold gift card codes and guests' addresses:
read them in SQS, never copy them, and delete each one when it is handled.

Alarms in production roll Lambda releases back; in dev the same alarms only
email (no canary).
