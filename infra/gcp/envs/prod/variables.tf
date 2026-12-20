variable "project_id" {
  description = "GCP project of production."
  type        = string
}

variable "region" {
  description = "Region of every resource (ADR-0001: Mexico)."
  type        = string
  default     = "northamerica-south1"
}

variable "github_repository" {
  description = "owner/name of the GitHub repository allowed to deploy."
  type        = string
}

variable "github_repository_id" {
  description = "Immutable repository id: gh api repos/<owner>/<repo> -q .id"
  type        = string
}

variable "github_repository_owner_id" {
  description = "Immutable owner id: gh api repos/<owner>/<repo> -q .owner.id"
  type        = string
}

variable "alert_email" {
  description = "Address for security alerts (Cloud SQL user changes). Empty: recorded, not notified."
  type        = string
  default     = ""
}

variable "registry_project_id" {
  description = "Project that owns the Artifact Registry repository (staging)."
  type        = string
}

variable "registry_repository_id" {
  description = "Artifact Registry repository id in registry_project_id."
  type        = string
  default     = "control-contable"
}

variable "registry_promoter_role_id" {
  description = "Custom role id created in registry_project_id by the staging modules/ci (image_promoter_role_id)."
  type        = string
  default     = "ccImagePromoter"
}

variable "db_tier" {
  description = "Cloud SQL tier for production (dedicated core: covered by the Cloud SQL SLA)."
  type        = string
  default     = "db-custom-1-3840"
}

variable "db_availability_type" {
  description = "ZONAL at launch; REGIONAL adds a hot standby for about twice the database cost (owner decision)."
  type        = string
  default     = "ZONAL"
}

variable "db_disk_size_gb" {
  description = "Initial Cloud SQL disk in GB (autoresize grows it; it never shrinks). Larger than staging for I/O headroom."
  type        = number
  default     = 20
}

variable "db_bootstrap_public_ip" {
  description = "Temporarily true only during the role bootstrap (runbook §3)."
  type        = bool
  default     = false
}

variable "create_workloads" {
  description = "False on the first apply; true once every secret has a version (runbook §4)."
  type        = bool
  default     = false
}

variable "api_min_instances" {
  description = "Warm API instances; 1 removes cold starts from the latency budget at a fixed idle cost."
  type        = number
  default     = 1
}

variable "api_max_instances" {
  description = "Upper bound of API instances (cost and DB connection guard)."
  type        = number
  default     = 6
}

variable "fcm_project_id" {
  description = "Firebase project for push reminders; empty disables push."
  type        = string
  default     = ""
}

variable "extra_services" {
  description = "Additional APIs to enable."
  type        = list(string)
  default     = []
}

variable "ai_enabled" {
  description = "Wire module_aiassist (ANTHROPIC_API_KEY secret env, AI_* env, AI alerts) into the API. True only after the key secret has a version (runbooks/aiassist.md, Enable AI)."
  type        = bool
  default     = false
}

variable "ai_settings" {
  description = "Overrides of the AI_* settings; defaults equal backend defaults in modules/app."
  type = object({
    extract_model                   = optional(string, "claude-haiku-5-5")
    escalation_model                = optional(string, "claude-sonnet-5-5")
    prices                          = optional(map(object({ input = number, output = number, cache_read = number, cache_write = number })))
    per_minute_call_limit           = optional(number, 6)
    trial_daily_call_limit          = optional(number, 30)
    paid_daily_call_limit           = optional(number, 100)
    user_daily_cost_cap_micro_usd   = optional(number, 500000)
    global_daily_cost_cap_micro_usd = optional(number, 20000000)
    circuit_failure_threshold       = optional(number, 5)
    circuit_cooldown                = optional(string, "1m")
  })
  default = {}
}
