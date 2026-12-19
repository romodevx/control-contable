terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # Partial configuration: the bucket comes from backend.hcl (git-ignored), created
  # once by runbooks/deploy-gcp.md §2. GCS state locking is native.
  backend "gcs" {
    prefix = "control-contable/staging"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = local.labels
}
