# Pipeline-Salesforce-AWS

**Owner:** kj-data
**Tracker:** none
**Status:** Extraction pipeline running on AWS dev; insights layer not started

## Summary

Portfolio project that shows how to connect Salesforce to AWS and produce reports with insights. The Salesforce org is loaded with the public *CRM Sales Opportunities* dataset (Kaggle, fictional hardware company), because no real Salesforce data was available; the use case is simulated. A serverless pipeline (Lambda in Docker, S3, EventBridge, Terraform) extracts Salesforce data into a raw / processed data lake.

## Phases

| Phase | Outcome | Status |
|-------|---------|--------|
| **1** — Dataset and Salesforce load | Kaggle data transformed and loaded into the Salesforce org (`crm_kaggle_dataset.ipynb`, `src/`) | Complete |
| **2** — Extraction pipeline on AWS | Lambda raw/processed, S3 data lake, multi-environment Terraform with remote state | Complete |
| **3** — Opportunity scoring and insights report | Prioritised follow-up list per sales agent in a `curated/` layer | Planned - no topic |

## What's built

- **Salesforce load** (`src/`): bulk load of 85 accounts and opportunities, repair of 2 accounts rejected for country, trim to 1,200 opportunities.
- **AWS pipeline** (`scripts/`, `terraform/`): `salesforce-raw-dev` extracts Account with credentials from Secrets Manager into `mi-salesforce-raw-dev`; an S3 event triggers `salesforce-processed-dev`, which writes the cleaned file to `mi-salesforce-processed-dev`. Least-privilege role per Lambda, immutable images, 14-day logs.
- **Infrastructure as code** (`terraform/`): `bootstrap/` (state bucket), `modules/data_lake`, `modules/container_lambda`, `envs/dev`, `envs/prod`. Runbook: `terraform/README.md`.

## Topics

| Topic | Title | Status |
|-------|-------|--------|
| [`terraform-multientorno`](terraform-multientorno/context.md) | Multi-environment Terraform with remote state | Done |

## Documents

| Topic | Document | Path |
|-------|----------|------|
| — | Agent context | [CONTEXT.md](CONTEXT.md) |
| — | Changelog | [CHANGELOG.md](CHANGELOG.md) |
| — | Findings | [findings.md](findings.md) |
| terraform-multientorno | Infrastructure runbook | [terraform/README.md](../../terraform/README.md) |

## Open decisions

| Decision | Options | Status |
|----------|---------|--------|
| Topic needed: opportunity scoring and insights report (scoring idea in the root `README.md`, 2026-12-01 entry) | Create topic / defer / drop | Proposed |
| How the insights report is produced | Lambda + pandas writing CSV to `curated/` / Athena + QuickSight | Proposed |

_States: **Proposed** (options listed, nothing chosen) · **Accepted** (chosen; the rationale goes in the CHANGELOG) · **Deprecated** (no longer relevant) · **Superseded** (replaced; link the new row)._
