# terraform-multientorno — Context

**Tracker:** none
**Status:** Done · **Owner:** kj-data

## Orientation

Restructure the flat `terraform/` root into a multi-environment layout with remote state in S3, following the HashiCorp style guide, and migrate the deployed dev infrastructure without recreating resources. Scope included the Proposal 1 fixes except tags. Out of scope: tags / `default_tags`, the `curated/` layer and scoring Lambda, CI, deploying prod.

## Rulings

- **Directory per environment (kj-data, 2026-12-20 11:15):** `envs/dev` and `envs/prod` as separate roots instead of workspaces. Verdict on single account and prod: per project CONTEXT Conventions ("Single AWS account, prod never deployed").
- **State bucket name in backend.tf (kj-data, 2026-12-20 11:20):** `pipeline-salesforce-tfstate-523859314548` is written literally in each `backend.tf`; no partial backend config. `bootstrap/` keeps local state (gitignored).
- **Buckets keep force_destroy = false (kj-data, 2026-12-20 11:25):** no destroy shortcut for dev; buckets are emptied by hand, all versions included, before any destroy.
- **EventBridge rule suffixed by environment (kj-data, 2026-12-20 11:27):** `salesforce-sync-daily-schedule-${var.environment}`; the rename recreated the disabled rule, its target and permission. Schedule toggled with `enable_schedule` (default false).
- **Log retention 14 days (kj-data, 2026-12-20 11:28):** `log_retention_days` default 14 on both Lambdas.
- **Lambda modules via for_each (kj-data, 2026-12-20 11:40):** a single `module "lambda"` with `for_each = { raw, processed }`, because moving `module.lambda_raw` into `module.lambda_raw.module.function` would nest a module inside itself. Addresses: `module.lambda["raw"]...`.

## Journal (newest first)

**2026-12-20:** Implemented and closed. Phase 0: state backed up to `~/tfstate-backup-2026-12-20/`, old root at No changes. Phase 1: state bucket created. Phase 3: state migrated with `init -migrate-state`; plan showed only the 4 orphan destroys; applied, then No changes. Phase 4: images `v2` pushed (ECR helper failed with `aws login` credentials, see findings), plan 3 add / 6 change / 3 destroy as expected, applied, end-to-end test passed (85 records raw → processed). Phase 5: old flat root deleted, prod re-validated, `terraform/README.md` written. Commit `e29651c` on branch `infra/terraform-multientorno`. Docs retrofitted into `docs/design/`. Close-out: design_check 0 FAIL, 0 WARN; Active Context current; README matches; 5 rulings project-wide in Conventions, 6 topic-scoped here.

## Document map

| File | Role | Load | What it holds |
|------|------|------|---------------|
| `terraform/README.md` (repo path) | deliverable | on-demand | Runbook: layout, first deploy, image release, testing, schedule, teardown notes |
| `terraform/envs/dev/moved.tf` (repo path) | reference | on-demand | Old → new state addresses used for the migration; safe to delete |
| `archive/research.md` | reference | on-demand | Project overview as of 2026-12-20 before the change (flat Terraform, data flow, Lambdas, src scripts) |
| `archive/plan.md` | draft | on-demand | Design doc with grill-me decisions and phases 0–5; its link to the research file predates the move |
