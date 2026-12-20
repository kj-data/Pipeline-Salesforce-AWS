# Pipeline-Salesforce-AWS — Agent Context

> **Purpose:** Orient any agent working on this project. Read this first, then stop as soon as the task is clear.
> **Last updated:** 2026-12-20

## Skills

Load by task, not all at once.

| Skill | When to load |
|-------|--------------|
| terraform-style-guide | Writing or reviewing anything under `terraform/` |
| research | Documenting how existing code works before a change |
| propose | Comparing two solution approaches before planning |
| make-plan | Writing a design doc for a change |
| grill-me | Stress-testing a plan one question at a time |
| implement | Executing an approved plan |
| project-spec-standard | Reading or writing anything under `docs/design/` |

Stage files from research / propose / make-plan go in `<topic>/working/` (research.md, proposal.md, plan.md), not in top-level `research/` or `plans/`.

## Active Context

**Load order:** this file → `{topic}/context.md` of the active topic → the files its document map marks `always` → only the files the task names. Never load `CHANGELOG.md`, `evidence/`, `archive/`, or a whole folder unless the task names the file.
**Active topics:** none. Last closed: `terraform-multientorno` (Done).
**Known findings:** `findings.md` — 3 entries, last 2026-12-20. Open it only when the task touches a subject it covers.

**Current state (2026-12-20):** Branch `infra/terraform-multientorno` pushed to origin, not yet merged into `main`. Terraform restructured into `bootstrap/` + `modules/` + `envs/dev` (deployed) + `envs/prod` (validate-only), with remote state in S3. Pipeline verified end to end on dev with images `v2`: Lambda raw → bucket raw → Lambda processed → bucket processed (85 Account records). EventBridge schedule is disabled.

**Next up:** open a pull request and merge `infra/terraform-multientorno` into `main`; open a topic for the opportunity-scoring / insights report layer (README Open decisions).
**Known issues:** uncommitted owner changes on the working tree (`README.md` log, `pyproject.toml`, `uv.lock`, deleted `main.py`, skill files) are outside any topic.

## Conventions

- **Single AWS account, prod never deployed (in force 2026-12-20; owner kj-data; source terraform-multientorno):** dev and prod share account 523859314548 in `us-east-2`; only `envs/dev` is applied. `envs/prod` is a skeleton checked with `terraform init -backend=false` + `validate`. Pedagogical portfolio project: keep AWS cost near zero.
- **Terraform layout and state (in force 2026-12-20; owner kj-data; source terraform-multientorno):** one root per environment under `terraform/envs/`, shared code in `terraform/modules/`; state in `s3://pipeline-salesforce-tfstate-523859314548/pipeline-salesforce-aws/<env>/terraform.tfstate` with `use_lockfile`. `required_version = ">= 1.10, < 2.0"`, `aws ~> 6.0`. No `default_tags` for now.
- **Secrets outside Terraform (in force 2026-12-20; owner kj-data; source terraform-multientorno):** Salesforce credentials live in Secrets Manager, created by hand; Terraform only receives the ARN (`salesforce_secret_arn`) and passes it to the raw Lambda as `SALESFORCE_SECRET_ARN`. Dev uses the existing secret `prod/salesforce/oauth`.
- **Image releases (in force 2026-12-20; owner kj-data; source terraform-multientorno):** ECR tags are IMMUTABLE and one `image_tag` (`vN`) is shared by both Lambdas, so every release publishes raw and processed. Procedure: `terraform/README.md` § Publicar una versión nueva.
- **Plan before apply (in force 2026-12-20; owner kj-data; source terraform-multientorno):** every `terraform apply` runs from a saved plan (`-out`) that the owner has reviewed; state migrations get their own apply, separate from functional changes.
- **terraform-multientorno-scoped rulings** live in `terraform-multientorno/context.md` § Rulings.
