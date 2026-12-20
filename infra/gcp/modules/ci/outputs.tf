output "workload_identity_provider" {
  description = "Full provider name for google-github-actions/auth (GitHub variable GCP_WIF_PROVIDER)."
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "deployer_service_account" {
  description = "Deployer service account email (GitHub variable GCP_DEPLOYER_SA)."
  value       = google_service_account.deployer.email
}

output "registry" {
  description = "Docker registry path <region>-docker.pkg.dev/<project>/<repo> (empty outside the registry environment)."
  value       = var.create_registry ? "${var.region}-docker.pkg.dev/${var.project_id}/${var.registry_repository_id}" : ""
}

output "image_promoter_role" {
  description = "Custom role for the production deployer on the repository (empty outside the registry environment)."
  value       = var.create_registry ? "projects/${var.project_id}/roles/${var.image_promoter_role_id}" : ""
}
