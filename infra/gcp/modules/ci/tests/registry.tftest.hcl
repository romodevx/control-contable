# Plan-only checks of the registry IAM (REL-09 N1, I5). The Google provider is mocked: no
# credentials and no GCP API call. Run: terraform -chdir=infra/gcp/modules/ci init
# -backend=false && terraform -chdir=infra/gcp/modules/ci test

mock_provider "google" {}

variables {
  project_id                 = "test-registry"
  region                     = "northamerica-south1"
  name_prefix                = "cc-test"
  github_repository          = "owner/repo"
  github_environment         = "staging"
  github_ref                 = "refs/heads/dev"
  github_repository_id       = "1"
  github_repository_owner_id = "2"
  runtime_service_accounts   = { api = "api@test-registry.iam.gserviceaccount.com" }
}

run "no_registry_no_registry_iam" {
  command = plan

  assert {
    condition     = length(google_project_iam_custom_role.image_promoter) == 0 && length(google_project_iam_member.deployer_scan_reader) == 0
    error_message = "Outside the registry project the module creates no registry role or scan grant."
  }
}

run "promoter_role_only_tags_and_reads" {
  command = plan

  variables {
    create_registry = true
  }

  assert {
    condition     = output.image_promoter_role == "projects/test-registry/roles/ccImagePromoter"
    error_message = "The promoter role id is the contract with envs/prod (registry_promoter_role_id)."
  }

  assert {
    condition     = contains(google_project_iam_custom_role.image_promoter[0].permissions, "artifactregistry.tags.create")
    error_message = "Promotion tags images prod-<sha>: tags.create is required."
  }

  assert {
    condition = length(setintersection(google_project_iam_custom_role.image_promoter[0].permissions, [
      "artifactregistry.repositories.uploadArtifacts",
      "artifactregistry.tags.update",
      "artifactregistry.tags.delete",
      "artifactregistry.versions.delete",
      "artifactregistry.packages.delete",
      "artifactregistry.repositories.deleteArtifacts",
    ])) == 0
    error_message = "The promoter may not push, move or delete tags, or delete images."
  }

  assert {
    condition = alltrue([for p in google_project_iam_custom_role.image_promoter[0].permissions :
    can(regex("^artifactregistry\\.(repositories\\.(get|downloadArtifacts)|(dockerimages|packages|versions|tags)\\.(get|list)|tags\\.create)$", p))])
    error_message = "Every promoter permission is a read or tags.create."
  }

  assert {
    condition     = google_artifact_registry_repository_iam_member.deployer_writer[0].role == "roles/artifactregistry.writer"
    error_message = "The staging deployer builds and pushes: it keeps writer on its own repository."
  }

  assert {
    condition     = google_project_iam_member.deployer_scan_reader[0].role == "roles/containeranalysis.occurrences.viewer"
    error_message = "The deploy job reads scan results of the registry project."
  }
}
