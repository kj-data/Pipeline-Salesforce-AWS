# Pipeline-Salesforce-AWS Changelog

Newest first. One `##` heading per day with activity. Write outcomes, not implementation steps. This file is appended to, never rewritten, and is not loaded by default.

## 2026-12-20

### docs — agent entry point
- Branch `infra/terraform-multientorno` pushed to origin. Added root `CLAUDE.md` pointing agents to `docs/design/CONTEXT.md`.

### docs — design folder created
- Retrofitted `docs/design/` (project-spec-standard): CONTEXT, README, CHANGELOG, findings, and topic `terraform-multientorno`. Research and plan moved from top-level `research/` and `plans/` into the topic archive.

### terraform-multientorno — multi-environment Terraform with remote state (Done)
- Flat `terraform/` root replaced by `bootstrap/` + `modules/data_lake` + `modules/container_lambda` + `envs/dev` + `envs/prod`. State moved to S3 (`pipeline-salesforce-tfstate-523859314548`, native locking).
- Dev migrated with 19 `moved` blocks: 0 resources recreated; 4 orphan IAM resources (`lambda_exec` role, `lambda_custom` policy, 2 attachments) destroyed.
- Second apply: ECR IMMUTABLE, log retention 14 days, raw Lambda reads `SALESFORCE_SECRET_ARN`, EventBridge rule renamed `salesforce-sync-daily-schedule-dev` (still disabled), both images at `v2`.
- End-to-end test: raw stored 85 Account records, processed wrote the cleaned copy one second later.
- Terraform rules added to `.gitignore`; `terraform.tfvars.example` per environment.

### Files (Pipeline-Salesforce-AWS, branch infra/terraform-multientorno)
- `terraform/**` (new; old flat root deleted), `scripts/**` (new), `.gitignore` (modified) — commit `e29651c`
- `docs/design/**` (new); `research/…`, `plans/…` (moved to `docs/design/terraform-multientorno/archive/`)

## 2026-11-19

### pipeline-aws — Lambdas deployed (from the root README log)
- Raw and processed Lambdas deployed from Docker images in ECR; ECR login fixed with the `ecr-login` credential helper. Two buckets instead of one so the processed Lambda cannot trigger itself.

## 2026-11-02

### salesforce-load — extraction and cleaning (commit a62f2cb)
- Local Account extraction to `raw/` with a metadata envelope ("data contract") and pandas cleaning to `processed/`.

### salesforce-load — dataset upload (commit 31dff2a)
- Kaggle CRM dataset transformed to Salesforce format and bulk-loaded; 2 accounts rejected for invalid billing country and repaired.
