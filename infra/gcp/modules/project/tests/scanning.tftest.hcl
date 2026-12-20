# Plan-only checks of the container scanning toggle (REL-09 I5). The Google provider is
# mocked: no credentials and no GCP API call. Run: terraform -chdir=infra/gcp/modules/project
# init -backend=false && terraform -chdir=infra/gcp/modules/project test

mock_provider "google" {}

variables {
  project_id = "test-project"
}

run "scanning_off_by_default" {
  command = plan

  assert {
    condition     = !contains(keys(google_project_service.this), "containerscanning.googleapis.com")
    error_message = "Only the registry project scans images; the default must not enable it."
  }
}

run "scanning_on_enables_both_apis" {
  command = plan

  variables {
    enable_container_scanning = true
  }

  assert {
    condition     = contains(keys(google_project_service.this), "containerscanning.googleapis.com")
    error_message = "enable_container_scanning must enable containerscanning.googleapis.com."
  }

  assert {
    condition     = contains(keys(google_project_service.this), "containeranalysis.googleapis.com")
    error_message = "The deploy gate reads occurrences through containeranalysis.googleapis.com."
  }
}
