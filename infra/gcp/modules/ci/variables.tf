variable "project_id" {
  description = "GCP project of the environment."
  type        = string
}

variable "region" {
  description = "Region of the Artifact Registry repository."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of resource names, e.g. cc-staging."
  type        = string
}

variable "github_repository" {
  description = "owner/name of the GitHub repository allowed to deploy."
  type        = string
}

variable "github_environment" {
  description = "GitHub environment the deploy job must run in (staging or production)."
  type        = string
}

variable "github_ref" {
  description = "Git ref the deploy job must run from (refs/heads/dev for staging, refs/heads/main for production)."
  type        = string
  validation {
    condition     = can(regex("^refs/heads/[A-Za-z0-9._/-]+$", var.github_ref))
    error_message = "github_ref must be a branch ref such as refs/heads/dev."
  }
}

variable "github_repository_id" {
  description = "Immutable numeric id of the repository: gh api repos/<owner>/<repo> -q .id"
  type        = string
  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "github_repository_id must be numeric."
  }
}

variable "github_repository_owner_id" {
  description = "Immutable numeric id of the repository owner: gh api repos/<owner>/<repo> -q .owner.id"
  type        = string
  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_owner_id))
    error_message = "github_repository_owner_id must be numeric."
  }
}

variable "github_workflow_path" {
  description = "The only workflow file allowed to deploy."
  type        = string
  default     = ".github/workflows/deploy.yml"
}

variable "runtime_service_accounts" {
  description = "Runtime service account emails the deployer may act as, keyed by workload."
  type        = map(string)
}

variable "create_registry" {
  description = "Create the Artifact Registry repository in this project (true in the registry environment only)."
  type        = bool
  default     = false
}

variable "registry_repository_id" {
  description = "Artifact Registry repository id."
  type        = string
  default     = "control-contable"
}

variable "registry_keep_versions" {
  description = "Most recent image versions always kept (rollback window)."
  type        = number
  default     = 30
}

variable "labels" {
  description = "Labels applied to the repository."
  type        = map(string)
  default     = {}
}

variable "image_promoter_role_id" {
  description = "Id of the custom role (registry project) that envs/prod binds to its deployer; must equal envs/prod registry_promoter_role_id."
  type        = string
  default     = "ccImagePromoter"
}
