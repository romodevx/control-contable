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
  description = "REQUEST_TIMEOUT of a handler; must stay below the 30 s Cloud Run timeout."
  type        = string
  default     = "10s"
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
