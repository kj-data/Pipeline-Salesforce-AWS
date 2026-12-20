# Pipeline-Salesforce-AWS — Findings

Durable facts that later topics need. Append one block per finding. Loaded only when a task touches a subject listed here. Split into `findings/{subject}.md` once this file passes about 150 lines.

## Docker / ECR: the ecr-login helper cannot read `aws login` credentials

- **Date:** 2026-12-20 · **Source topic:** `terraform-multientorno`
- **Finding:** With AWS CLI v2 `aws login` credentials, `docker push` to ECR fails ("no basic auth credentials"); `docker login --password-stdin` also fails because the Windows credential store rejects the long ECR token ("The stub received bad data"). Fix: `aws configure export-credentials --format powershell | Invoke-Expression` before pushing.
- **Provenance:** `terraform-multientorno/context.md` Journal 2026-12-20; runbook `terraform/README.md`

## Git Bash: AWS CLI paths starting with `/` get rewritten

- **Date:** 2026-12-20 · **Source topic:** `terraform-multientorno`
- **Finding:** In Git Bash, arguments such as `--log-group-name /aws/lambda/...` are converted to Windows paths and the call fails validation. Prefix the command with `MSYS_NO_PATHCONV=1`, or use PowerShell.
- **Provenance:** `terraform-multientorno/context.md` Journal 2026-12-20

## Salesforce: BillingCountry rejects some dataset country values

- **Date:** 2026-12-20 · **Source topic:** `terraform-multientorno`
- **Finding:** The org's country picklist rejects `Philipines` and `Korea` (FIELD_INTEGRITY_EXCEPTION). The accounts Bioholding and Hottechi were recreated without BillingCountry; the original value is in `Description` (`billing_country_original=...`). Joins on country must account for this.
- **Provenance:** `terraform-multientorno/archive/research.md` § 3
