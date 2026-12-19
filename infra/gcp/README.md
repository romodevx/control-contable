# infra/gcp

Terraform for the shared environments on Google Cloud (ADR-0001, REL-01). The procedure
(bootstrap, apply order, secrets, deploys, rollback, cost) is
[docs/runbooks/deploy-gcp.md](../../docs/runbooks/deploy-gcp.md). Local development stays
in [infra/local](../local).

```
modules/
  project/   APIs every environment needs
  network/   VPC, Cloud Run subnet (Direct VPC egress), private services access
  database/  Cloud SQL PostgreSQL 18, private IP, backups + PITR in-region; no users
  app/       service accounts, Secret Manager (declared, never valued), api service,
             worker pool, migrate job
  ci/        Workload Identity Federation for GitHub Actions, deployer SA, Artifact Registry
envs/
  staging/   scales to zero; owns the image registry; deploys from dev
  prod/      larger sizing; pulls staging's images; deploys from main with approval
db/
  bootstrap-roles.sql   one-time cc_* role bootstrap on Cloud SQL
```

Rules: provider pinned (`~> 8.12`, lock file committed for linux/darwin); no secret values,
passwords or project ids in code: `terraform.tfvars` and `backend.hcl` are git-ignored
(copy the `*.example` files); state in a versioned GCS bucket; CI checks `fmt`,
`validate` and the plan-only `terraform test` of `modules/app` (mocked provider, no
credentials; `.github/workflows/infra.yml`), every `apply` is run by the owner.
