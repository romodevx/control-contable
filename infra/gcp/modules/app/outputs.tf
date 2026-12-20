output "service_accounts" {
  description = "Runtime service account email per workload (api, worker, migrate)."
  value       = { for k, sa in google_service_account.runtime : k => sa.email }
}

output "secret_ids" {
  description = "Secret Manager ids that must have a version before create_workloads (runbook §4): exactly the secrets some workload references, so a feature-gated secret (AI, subscriptions) appears only while its feature is enabled."
  value       = sort(distinct(flatten([for w, envs in local.secret_env : [for id in values(envs) : google_secret_manager_secret.this[id].secret_id]])))
}

output "ai_secret_id" {
  description = "Secret Manager id of ANTHROPIC_API_KEY. Valued by hand only when enabling AI (runbooks/aiassist.md)."
  value       = google_secret_manager_secret.this["anthropic-api-key"].secret_id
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
