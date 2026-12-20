# CI/CD identity: GitHub Actions authenticates with Workload Identity Federation (OIDC,
# no JSON keys) and impersonates one deployer service account per environment. The
# provider only accepts tokens from this repository AND the GitHub environment named in
# var.github_environment, so a fork, another branch's ad-hoc workflow or a job without
# the protected environment cannot deploy. Optionally owns the Artifact Registry
# repository (the registry environment, staging; prod deploys the same digests).

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"         = "assertion.sub"
    "attribute.repository"   = "assertion.repository"
    "attribute.ref"          = "assertion.ref"
    "attribute.environment"  = "assertion.environment"
    "attribute.workflow_ref" = "assertion.job_workflow_ref"
  }

  # REL-09 F5: only this repository (by immutable id, not just by name, which can be
  # re-registered), only the deploy workflow file at the allowed branch, only jobs in
  # the allowed GitHub environment. Another workflow on the same branch that declares the
  # environment cannot mint the deployer.
  attribute_condition = join(" && ", [
    "assertion.repository == '${var.github_repository}'",
    "assertion.repository_id == '${var.github_repository_id}'",
    "assertion.repository_owner_id == '${var.github_repository_owner_id}'",
    "assertion.environment == '${var.github_environment}'",
    "assertion.ref == '${var.github_ref}'",
    "assertion.job_workflow_ref == '${var.github_repository}/${var.github_workflow_path}@${var.github_ref}'",
  ])

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "deployer" {
  project      = var.project_id
  account_id   = "${var.name_prefix}-deployer"
  display_name = "GitHub Actions deployer (${var.github_environment})"
}

resource "google_service_account_iam_member" "deployer_wif" {
  service_account_id = google_service_account.deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.environment/${var.github_environment}"
}

# Deploy revisions of the services, worker pools and jobs, and execute the migrate job.
resource "google_project_iam_member" "deployer_run" {
  project = var.project_id
  role    = "roles/run.developer"
  member  = "serviceAccount:${google_service_account.deployer.email}"
}

# actAs only on the runtime identities it deploys, never project-wide.
resource "google_service_account_iam_member" "deployer_act_as" {
  for_each           = var.runtime_service_accounts
  service_account_id = "projects/${var.project_id}/serviceAccounts/${each.value}"
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.deployer.email}"
}

# --- Artifact Registry (registry environment only) -------------------------------------

resource "google_artifact_registry_repository" "images" {
  count         = var.create_registry ? 1 : 0
  project       = var.project_id
  location      = var.region
  repository_id = var.registry_repository_id
  format        = "DOCKER"
  description   = "control-contable backend images (api, worker, migrate)"
  labels        = var.labels

  docker_config {
    immutable_tags = true # a tag is a git SHA: one tag, one digest, forever
  }

  cleanup_policy_dry_run = false

  # Images production runs or ran are tagged prod-<sha> on promotion and never deleted,
  # so a rollback target cannot age out (REL-09 F10).
  cleanup_policies {
    id     = "keep-production"
    action = "KEEP"
    condition {
      tag_state    = "TAGGED"
      tag_prefixes = ["prod-"]
    }
  }

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = var.registry_keep_versions
    }
  }

  cleanup_policies {
    id     = "delete-old"
    action = "DELETE"
    condition {
      older_than = "2592000s" # 30 days, unless kept by keep-recent
    }
  }
}

resource "google_artifact_registry_repository_iam_member" "deployer_writer" {
  count      = var.create_registry ? 1 : 0
  project    = var.project_id
  location   = var.region
  repository = google_artifact_registry_repository.images[0].repository_id
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.deployer.email}"
}

# REL-09 I5: the deploy job reads the scan results (Artifact Analysis occurrences) of
# the digests it is about to deploy and refuses CRITICAL findings. Occurrences live in
# the registry project; read-only.
resource "google_project_iam_member" "deployer_scan_reader" {
  count   = var.create_registry ? 1 : 0
  project = var.project_id
  role    = "roles/containeranalysis.occurrences.viewer"
  member  = "serviceAccount:${google_service_account.deployer.email}"
}

# REL-09 N1: the production deployer only promotes. It resolves and pulls digests, verifies
# their attestations and tags them prod-<sha>; it never pushes, moves or deletes. No
# predefined role is that narrow (writer can push), so this custom role is bound on the
# repository by envs/prod. Tags are immutable, so tags.create cannot repoint a tag.
resource "google_project_iam_custom_role" "image_promoter" {
  count       = var.create_registry ? 1 : 0
  project     = var.project_id
  role_id     = var.image_promoter_role_id
  title       = "control-contable image promoter"
  description = "Read images and create tags in the image repository (production promotion). No push, no delete."
  permissions = [
    "artifactregistry.repositories.get",
    "artifactregistry.repositories.downloadArtifacts",
    "artifactregistry.dockerimages.get",
    "artifactregistry.dockerimages.list",
    "artifactregistry.packages.get",
    "artifactregistry.packages.list",
    "artifactregistry.versions.get",
    "artifactregistry.versions.list",
    "artifactregistry.tags.get",
    "artifactregistry.tags.list",
    "artifactregistry.tags.create",
  ]
}
