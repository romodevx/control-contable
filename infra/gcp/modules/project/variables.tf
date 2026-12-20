variable "project_id" {
  description = "GCP project whose APIs are enabled."
  type        = string
}

variable "extra_services" {
  description = "Additional APIs to enable (e.g. fcm.googleapis.com when Firebase lives in this project)."
  type        = list(string)
  default     = []
}

variable "alert_email" {
  description = "Address that receives security alerts. Empty: the alert is still recorded in Cloud Monitoring but notifies nobody. Set it in terraform.tfvars, never in code."
  type        = string
  default     = ""
}

variable "enable_container_scanning" {
  description = "Enable Artifact Analysis automatic image scanning (containerscanning.googleapis.com). True in the registry project (staging); billed per scanned image."
  type        = bool
  default     = false
}
