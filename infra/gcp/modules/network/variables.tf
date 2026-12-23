variable "project_id" {
  description = "GCP project that owns the network."
  type        = string
}

variable "region" {
  description = "Region of the Cloud Run subnet."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of every resource name, e.g. kt-staging."
  type        = string
}

variable "run_subnet_cidr" {
  description = "CIDR of the subnet Cloud Run Direct VPC egress uses. Direct VPC egress uses about two IPs per instance; a /24 is ample at launch scale."
  type        = string
  default     = "10.10.0.0/24"
}

variable "private_services_prefix_length" {
  description = "Prefix length of the range reserved for private services access (Cloud SQL private IP)."
  type        = number
  default     = 20
}
