output "service_accounts" {
  description = "Runtime service account email per workload (api, worker, migrate)."
  value       = { for k, sa in google_service_account.runtime : k => sa.email }
}

output "secret_ids" {
  description = "Secret Manager ids to value with `gcloud secrets versions add` (runbook §4)."
  value       = sort([for s in google_secret_manager_secret.this : s.secret_id])
}

output "api_service_name" {
  description = "Cloud Run service of the API."
  value       = "${var.name_prefix}-api"
}

output "worker_pool_name" {
  description = "Cloud Run worker pool of the worker."
  value       = "${var.name_prefix}-worker"
}

output "migrate_job_name" {
  description = "Cloud Run job that runs the migrations."
  value       = "${var.name_prefix}-migrate"
}

output "api_url" {
  description = "Default HTTPS URL of the API (empty until create_workloads)."
  value       = one(google_cloud_run_v2_service.api[*].uri)
}

output "db_ca_path" {
  description = "Path of the mounted server CA; the DSN secrets use sslrootcert=<this>."
  value       = "${local.db_ca_dir}/${local.db_ca_file}"
}
