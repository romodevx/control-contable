# Plan-only checks of what production may do in the staging registry (REL-09 N1, I5). The
# Google provider is mocked: no credentials, no state, no GCP API call. Run from the repo
# root: terraform -chdir=infra/gcp/envs/prod init -backend=false && terraform -chdir=infra/gcp/envs/prod test

mock_provider "google" {
  mock_data "google_project" {
    defaults = {
      number = "123456789"
    }
  }
}

variables {
  project_id                 = "test-prod"
  registry_project_id        = "test-staging"
  github_repository          = "owner/repo"
  github_repository_id       = "1"
  github_repository_owner_id = "2"
}

run "prod_deployer_only_promotes" {
  command = plan

  assert {
    condition     = google_artifact_registry_repository_iam_member.prod_deployer_promotes.role == "projects/test-staging/roles/ccImagePromoter"
    error_message = "The prod deployer gets the custom promoter role of the registry project, never writer."
  }

  assert {
    condition     = google_artifact_registry_repository_iam_member.prod_deployer_promotes.project == "test-staging"
    error_message = "The promoter binding is on the staging repository."
  }

  assert {
    condition     = google_project_iam_member.prod_deployer_reads_scans.role == "roles/containeranalysis.occurrences.viewer" && google_project_iam_member.prod_deployer_reads_scans.project == "test-staging"
    error_message = "The prod deploy re-checks scan results in the registry project (read-only)."
  }

  assert {
    condition     = google_artifact_registry_repository_iam_member.prod_pulls_staging_images.role == "roles/artifactregistry.reader"
    error_message = "The prod Cloud Run service agent only reads the staging images."
  }
}
