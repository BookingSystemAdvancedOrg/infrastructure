# Restoring data

Every data table has point-in-time recovery (35 days). A restore always makes a
new table. It never changes the live one. Region eu-north-1, dev tables carry a
`dev-` prefix. Check the account first (`aws sts get-caller-identity`).
Prod restores wait for the owner's go-ahead.

Write down the restore point: a time (UTC) just before the damage.

## A. One restaurant lost data (the table is fine)

Covers `menu`, `live-layout-element` and `published-layout-snapshot` (the list
in `application/scripts/restore-tenant.py`). Other tables need a new review
before they are added: their rows can carry messages, money or guest data.

1. Restore next to the live table. The copy's name must start with the live
   table's name and a hyphen:

       aws dynamodb restore-table-to-point-in-time \
         --source-table-name dev-menu --target-table-name dev-menu-restore \
         --restore-date-time 2026-01-01T12:00:00Z
       aws dynamodb wait table-exists --table-name dev-menu-restore

2. Dry run (from `application/`), read the counts per item type:

       python scripts/restore-tenant.py --source dev-menu-restore \
         --target dev-menu --tenant <tenantId>

   `missing` rows will be written back, including ones deleted on purpose after
   the restore point (narrow with `--prefix`). `newer` rows changed after the
   restore point and stay unless you add `--force`, which overwrites them.
3. Run again with `--apply`. A `raced` row changed during the run: repeat.
4. Run again every guest erasure made after the restore point.
5. Delete the copy: `aws dynamodb delete-table --table-name dev-menu-restore`

For layouts, restore both layout tables to the same restore point.

## B. A whole table is lost

1. Stop infrastructure merges. An apply now creates an empty table in its place.
2. Restore under the **original name**.
   - Table deleted: restore the backup DynamoDB made at deletion (kept 35 days):
     `aws dynamodb list-backups --backup-type SYSTEM`, then
     `aws dynamodb restore-table-from-backup --target-table-name <name> --backup-arn <arn>`
   - Table exists but is wrong or empty: this is path A, or restore to a
     temporary name, delete the broken table and restore the temporary table's
     point in time under the original name. Deletion protection must be turned
     off for that delete: owner's decision.
3. Import into Terraform if the state no longer holds it (the plan says
   "create"). Add to the root module in a PR, and remove it after the apply:

       import {
         to = module.menu.aws_dynamodb_table.menu
         id = var.environment == "prod" ? "menu" : "${var.environment}-menu"
       }

4. A restored table comes back without its settings. Let the pipeline apply and
   check in the plan that each returns (the table's `main.tf` is the list):
   - streams (the stream ARN is new)
   - TTL
   - point-in-time recovery
   - deletion protection
   - event source mappings (replaced, because the stream ARN is new)
   - tags
   The plan must show no replace or destroy of the table itself.
5. New mappings start at `LATEST`: writes made between the restore and the apply
   send no notice and start no follow-up. Check bookings, orders and catering
   requests from that window by hand.
6. Run again every guest erasure made after the restore point.

## Drill

Path A on `dev-menu`, then delete the temporary table.

| Date | Restore took | Whole drill | Temporary table deleted |
|---|---|---|---|
| not yet run | | | |
