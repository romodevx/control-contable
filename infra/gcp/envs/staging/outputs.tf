output "github_variables" {
  description = "Values for the GitHub environment 'staging' variables (runbook §6)."
  value = {
    GCP_PROJECT_ID   = var.project_id
    GCP_REGION       = var.region
    GCP_WIF_PROVIDER = module.ci.workload_identity_provider
    GCP_DEPLOYER_SA  = module.ci.deployer_service_account
    GCP_REGISTRY     = module.ci.registry
    API_SERVICE      = module.app.api_service_name
    WORKER_POOL      = module.app.worker_pool_name
    MIGRATE_JOB      = module.app.migrate_job_name
  }
}

output "secret_ids" {
  description = "Secrets to value before create_workloads = true."
  value       = module.app.secret_ids
}

output "ai_secret_id" {
  description = "ANTHROPIC_API_KEY secret, valued by hand only when enabling AI."
  value       = module.app.ai_secret_id
}

output "db_connection_name" {
  description = "Cloud SQL connection name for the Auth Proxy (bootstrap only)."
  value       = module.database.connection_name
}

output "db_private_ip" {
  description = "Host of the DATABASE_URL secrets."
  value       = module.database.private_ip
}

output "api_url" {
  description = "Default URL of the staging API."
  value       = module.app.api_url
}

output "db_ca_path" {
  description = "sslrootcert path for the DSN secrets (runbook §3.2)."
  value       = module.app.db_ca_path
}
