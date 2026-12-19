variable "project_id" {
  description = "GCP project of the instance."
  type        = string
}

variable "region" {
  description = "Region of the instance and of its backups."
  type        = string
}

variable "instance_name" {
  description = "Cloud SQL instance name."
  type        = string
}

variable "database_name" {
  description = "Application database (the cc_* roles are created in it, runbook §3)."
  type        = string
  default     = "control_contable"
}

variable "tier" {
  description = "Machine tier. Enterprise edition: db-f1-micro / db-g1-small (shared core) or db-custom-<vCPU>-<MiB>."
  type        = string
}

variable "availability_type" {
  description = "ZONAL or REGIONAL (HA standby, about twice the cost)."
  type        = string
  default     = "ZONAL"
  validation {
    condition     = contains(["ZONAL", "REGIONAL"], var.availability_type)
    error_message = "availability_type must be ZONAL or REGIONAL."
  }
}

variable "disk_size_gb" {
  description = "Initial SSD size in GB; autoresize grows it."
  type        = number
  default     = 10
}

variable "disk_autoresize_limit_gb" {
  description = "Upper bound of disk autoresize in GB (cost guard)."
  type        = number
  default     = 100
}

variable "backup_start_time" {
  description = "Daily backup window start, HH:MM UTC."
  type        = string
  default     = "08:00"
}

variable "pitr_days" {
  description = "Days of write-ahead log kept for point-in-time recovery (1-7)."
  type        = number
  default     = 7
}

variable "retained_backups" {
  description = "Number of automated daily backups kept."
  type        = number
  default     = 14
}

variable "enable_public_ip" {
  description = "Temporary public IP (no authorized networks, Auth Proxy only) for the one-time role bootstrap. Keep false otherwise."
  type        = bool
  default     = false
}

variable "network_id" {
  description = "VPC id for the private IP."
  type        = string
}

variable "private_services_connection" {
  description = "Id of the private services connection the instance waits for."
  type        = string
}

variable "labels" {
  description = "Labels applied to the instance."
  type        = map(string)
  default     = {}
}
