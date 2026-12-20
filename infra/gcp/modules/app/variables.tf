variable "project_id" {
  description = "GCP project of the workloads."
  type        = string
}

variable "region" {
  description = "Region of every workload and secret replica."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of every resource name, e.g. cc-staging."
  type        = string
}

variable "app_env" {
  description = "APP_ENV the binaries run with: staging or production."
  type        = string
  validation {
    condition     = contains(["staging", "production"], var.app_env)
    error_message = "app_env must be staging or production (dev is local only)."
  }
}

variable "create_workloads" {
  description = "Create the Cloud Run api, worker and migrate job. False until every secret has a version (runbook §4)."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Terraform-side deletion protection of the Cloud Run resources."
  type        = bool
  default     = true
}

variable "network_name" {
  description = "VPC for Direct VPC egress."
  type        = string
}

variable "subnet_name" {
  description = "Subnet for Direct VPC egress."
  type        = string
}

variable "log_level" {
  description = "LOG_LEVEL of the api and worker."
  type        = string
  default     = "INFO"
}

variable "key_ids" {
  description = "Active key ids of the sealing keys (RFC_ENC_KEY_ID, AUTH_EMAIL_KEY_ID, AUTH_OUTBOX_KEY_ID, PUSH_TOKEN_ENC_KEY_ID, AUTH_ACCESS_TOKEN_KEY_ID). Changed only through runbooks/key-rotation.md."
  type        = map(string)
  default = {
    RFC_ENC_KEY_ID           = "1"
    AUTH_EMAIL_KEY_ID        = "1"
    AUTH_OUTBOX_KEY_ID       = "1"
    PUSH_TOKEN_ENC_KEY_ID    = "1"
    AUTH_ACCESS_TOKEN_KEY_ID = "1"
  }
}

variable "trusted_proxy_hops" {
  description = "TRUSTED_PROXY_HOPS: Cloud Run's front end appends one X-Forwarded-For hop. Raise only behind an extra load balancer."
  type        = number
  default     = 1
}

variable "rate_limit_rps" {
  description = "RATE_LIMIT_RPS per client."
  type        = number
  default     = 10
}

variable "rate_limit_burst" {
  description = "RATE_LIMIT_BURST per client."
  type        = number
  default     = 20
}

variable "request_timeout" {
  description = "REQUEST_TIMEOUT of a handler; must stay below api_timeout (the Cloud Run timeout)."
  type        = string
  default     = "10s"
}

variable "api_timeout" {
  description = "Cloud Run request timeout of an API revision, in seconds (\"<n>s\"). Must exceed request_timeout so the handler times out first and answers its own error."
  type        = string
  default     = "30s"
  validation {
    condition     = can(regex("^[0-9]+s$", var.api_timeout))
    error_message = "api_timeout must be written as <n>s."
  }
  validation {
    condition     = !can(regex("^[0-9]+s$", var.request_timeout)) || tonumber(trimsuffix(var.api_timeout, "s")) > tonumber(trimsuffix(var.request_timeout, "s"))
    error_message = "api_timeout must be greater than request_timeout."
  }
}

variable "api_startup_probe" {
  description = "Startup probe of the API on /healthz. The defaults allow 30 s for start-up (migrations already ran in the job)."
  type = object({
    period_seconds    = number
    timeout_seconds   = number
    failure_threshold = number
  })
  default = {
    period_seconds    = 2
    timeout_seconds   = 2
    failure_threshold = 15
  }
  validation {
    condition = alltrue([
      for v in values(var.api_startup_probe) : floor(v) == v
    ]) && var.api_startup_probe.failure_threshold >= 1 && var.api_startup_probe.timeout_seconds >= 1 && var.api_startup_probe.timeout_seconds <= var.api_startup_probe.period_seconds && var.api_startup_probe.period_seconds <= 240
    error_message = "api_startup_probe: whole seconds, failure_threshold >= 1, 1 <= timeout_seconds <= period_seconds <= 240 (Cloud Run rejects anything else only at apply)."
  }
}

variable "api_liveness_probe" {
  description = "Liveness probe of the API on /healthz. A restart after period x threshold of failures."
  type = object({
    period_seconds    = number
    timeout_seconds   = number
    failure_threshold = number
  })
  default = {
    period_seconds    = 30
    timeout_seconds   = 3
    failure_threshold = 3
  }
  validation {
    condition = alltrue([
      for v in values(var.api_liveness_probe) : floor(v) == v
    ]) && var.api_liveness_probe.failure_threshold >= 1 && var.api_liveness_probe.timeout_seconds >= 1 && var.api_liveness_probe.timeout_seconds <= var.api_liveness_probe.period_seconds && var.api_liveness_probe.period_seconds <= 3600
    error_message = "api_liveness_probe: whole seconds, failure_threshold >= 1, 1 <= timeout_seconds <= period_seconds <= 3600 (Cloud Run rejects anything else only at apply)."
  }
}

variable "api_cpu" {
  description = "vCPU of an API instance."
  type        = string
  default     = "1"
}

variable "api_memory" {
  description = "Memory of an API instance. argon2id hashing and image work need at least 1 GiB."
  type        = string
  default     = "1Gi"
  validation {
    condition     = can(regex("^[0-9]+Gi$", var.api_memory)) && tonumber(trimsuffix(var.api_memory, "Gi")) >= 1
    error_message = "api_memory must be at least 1Gi, written as <n>Gi."
  }
}

variable "api_gomemlimit" {
  description = "GOMEMLIMIT of the API: about 85% of api_memory, leaving headroom for non-heap memory."
  type        = string
  default     = "870MiB"
}

variable "api_concurrency" {
  description = "Requests per API instance. Each argon2id hash holds its memory parameter for the hash duration."
  type        = number
  default     = 40
}

variable "api_min_instances" {
  description = "Warm API instances (0 scales to zero; 1 removes cold starts at a fixed cost)."
  type        = number
  default     = 0
}

variable "api_max_instances" {
  description = "Upper bound of API instances (cost and DB connection guard)."
  type        = number
  default     = 4
}

variable "worker_instances" {
  description = "Worker pool instances. 1 is enough (jobs run under a leader lock); 0 pauses every job."
  type        = number
  default     = 1
}

variable "worker_cpu" {
  description = "vCPU of the worker."
  type        = string
  default     = "1"
}

variable "worker_memory" {
  description = "Memory of the worker."
  type        = string
  default     = "512Mi"
}

variable "migrate_timeout" {
  description = "Timeout of one migrate job execution (\"<n>s\"). Long backfills belong in their own runbook, not in migrate up."
  type        = string
  default     = "900s"
  validation {
    condition     = can(regex("^[0-9]+s$", var.migrate_timeout))
    error_message = "migrate_timeout must be written as <n>s."
  }
}

variable "migrate_cpu" {
  description = "vCPU of the migrate job: a whole Cloud Run CPU size."
  type        = string
  default     = "1"
  validation {
    condition     = contains(["1", "2", "4", "6", "8"], var.migrate_cpu)
    error_message = "migrate_cpu must be one of 1, 2, 4, 6 or 8."
  }
}

variable "migrate_memory" {
  description = "Memory of the migrate job (\"<n>Mi\" or \"<n>Gi\", at least 512Mi)."
  type        = string
  default     = "512Mi"
  validation {
    condition = can(regex("^[0-9]+(Mi|Gi)$", var.migrate_memory)) && (
      endswith(var.migrate_memory, "Gi") ? tonumber(trimsuffix(var.migrate_memory, "Gi")) >= 1 : tonumber(trimsuffix(var.migrate_memory, "Mi")) >= 512
    )
    error_message = "migrate_memory must be written as <n>Mi or <n>Gi and be at least 512Mi."
  }
}

variable "worker_gomemlimit" {
  description = "GOMEMLIMIT of the worker: about 85% of worker_memory."
  type        = string
  default     = "430MiB"
}

variable "fcm_project_id" {
  description = "Firebase project for push reminders (FCM_PROJECT_ID). Empty disables push and grants nothing."
  type        = string
  default     = ""
}

variable "labels" {
  description = "Labels applied to every resource that takes them."
  type        = map(string)
  default     = {}
}

variable "db_server_ca_cert" {
  description = "PEM of the Cloud SQL server CA (public), mounted for sslmode=verify-ca."
  type        = string
}

variable "ai_enabled" {
  description = "Wire module_aiassist into the API: inject ANTHROPIC_API_KEY from Secret Manager, set the AI_* env and create the AI log alerts. True only after the secret has a version (runbooks/aiassist.md, Enable AI). The module flag itself stays a separate, per-account decision."
  type        = bool
  default     = false
}

variable "subscriptions_enabled" {
  description = "Wire RevenueCat and the cc_webhook database secret into API and worker. False until every secret has a version and the M7 launch gates permit it."
  type        = bool
  default     = false
}

variable "subscriptions_settings" {
  description = "Non-secret RevenueCat settings shared by API and worker. Used only when subscriptions_enabled."
  type = object({
    mode                  = optional(string, "live")
    project_id            = optional(string, "")
    accepted_environments = optional(list(string), [])
    product_periods       = optional(map(string), {})
    entitlement_id        = optional(string, "pro")
    sandbox_allowed_users = optional(list(string), [])
  })
  default = {}

  validation {
    condition     = contains(["live", "fake"], var.subscriptions_settings.mode)
    error_message = "subscriptions_settings.mode must be live or fake."
  }

  validation {
    condition     = !var.subscriptions_enabled || var.subscriptions_settings.mode == "live"
    error_message = "The shared Cloud Run module cannot use RevenueCat fake mode; fake is dev-only."
  }

  validation {
    condition = alltrue([
      for environment in var.subscriptions_settings.accepted_environments :
      contains(["SANDBOX", "PRODUCTION"], environment)
    ]) && length(distinct(var.subscriptions_settings.accepted_environments)) == length(var.subscriptions_settings.accepted_environments)
    error_message = "subscriptions_settings.accepted_environments may contain unique SANDBOX and PRODUCTION values only."
  }

  validation {
    condition = !var.subscriptions_enabled || toset(var.subscriptions_settings.accepted_environments) == (
      var.app_env == "production" ? toset(["SANDBOX", "PRODUCTION"]) : toset(["SANDBOX"])
    )
    error_message = "staging accepts SANDBOX only; production accepts SANDBOX and PRODUCTION."
  }

  validation {
    condition = alltrue([
      for period in values(var.subscriptions_settings.product_periods) :
      contains(["weekly", "monthly", "yearly"], period)
    ])
    error_message = "subscriptions_settings.product_periods values must be weekly, monthly or yearly."
  }

  validation {
    condition = !var.subscriptions_enabled || (
      trimspace(var.subscriptions_settings.project_id) != "" &&
      trimspace(var.subscriptions_settings.entitlement_id) != "" &&
      length(var.subscriptions_settings.product_periods) > 0 &&
      alltrue([for product in keys(var.subscriptions_settings.product_periods) : trimspace(product) != "" && length(product) <= 100])
    )
    error_message = "Enabled subscriptions need a project id, entitlement id and product-period map with product ids up to 100 characters."
  }
}

variable "ai_settings" {
  description = "AI_* settings of the API, used only when ai_enabled. Defaults equal the backend defaults (backend/internal/platform/config/ai.go). prices = null keeps the backend's built-in price table; otherwise micro-USD per million tokens per model, and it must price both models."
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

  validation {
    condition     = trimspace(var.ai_settings.extract_model) != "" && trimspace(var.ai_settings.escalation_model) != ""
    error_message = "ai_settings.extract_model and escalation_model must be non-empty."
  }

  validation {
    condition = alltrue([
      for v in [
        var.ai_settings.per_minute_call_limit,
        var.ai_settings.trial_daily_call_limit,
        var.ai_settings.paid_daily_call_limit,
        var.ai_settings.circuit_failure_threshold,
      ] : v >= 1 && v <= 1000000 && floor(v) == v
    ])
    error_message = "ai_settings call limits and circuit_failure_threshold must be integers from 1 to 1000000."
  }

  validation {
    condition = alltrue([
      for v in [var.ai_settings.user_daily_cost_cap_micro_usd, var.ai_settings.global_daily_cost_cap_micro_usd] :
      v >= 1 && v <= 1000000000000 && floor(v) == v
    ])
    error_message = "ai_settings cost caps must be integer micro-USD from 1 to 10^12."
  }

  validation {
    condition     = var.ai_settings.global_daily_cost_cap_micro_usd >= var.ai_settings.user_daily_cost_cap_micro_usd
    error_message = "ai_settings.global_daily_cost_cap_micro_usd must be at least user_daily_cost_cap_micro_usd."
  }

  validation {
    condition     = can(regex("^([0-9]+(ms|s|m|h))+$", var.ai_settings.circuit_cooldown)) && !can(regex("^(0+(ms|s|m|h))+$", var.ai_settings.circuit_cooldown))
    error_message = "ai_settings.circuit_cooldown must be a positive Go duration such as 1m or 30s."
  }

  validation {
    condition = var.ai_settings.prices == null ? alltrue([
      for m in [var.ai_settings.extract_model, var.ai_settings.escalation_model] :
      contains(["claude-haiku-5-5", "claude-sonnet-5-5"], m)
      ]) : (
      contains(keys(var.ai_settings.prices), var.ai_settings.extract_model) &&
      contains(keys(var.ai_settings.prices), var.ai_settings.escalation_model) &&
      alltrue(flatten([
        for p in values(var.ai_settings.prices) : [
          for v in [p.input, p.output, p.cache_read, p.cache_write] : v >= 0 && floor(v) == v
        ]
      ]))
    )
    error_message = "ai_settings.prices must price both models with non-negative integer micro-USD values; with prices = null both models must be in the backend's built-in table (claude-haiku-5-5, claude-sonnet-5-5), or the API refuses to start."
  }
}

variable "alert_notification_channels" {
  description = "Cloud Monitoring notification channel ids for AI and subscriptions alerts (from the project module). Empty: alerts are recorded but notify nobody."
  type        = list(string)
  default     = []
}
