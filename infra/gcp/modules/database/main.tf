# Cloud SQL for PostgreSQL 18 (ADR-0001): private IP only, TLS required, automated
# backups and PITR kept in the region (data residency), deletion protection on both
# Terraform and the API. Terraform creates the database but NO users: the bootstrap
# superuser password and the kt_* roles are set by hand (runbooks/deploy-gcp.md §3), so
# no password ever lands in the Terraform state.

resource "google_sql_database_instance" "this" {
  project             = var.project_id
  name                = var.instance_name
  region              = var.region
  database_version    = "POSTGRES_18"
  deletion_protection = true

  settings {
    edition                     = "ENTERPRISE"
    tier                        = var.tier
    availability_type           = var.availability_type
    disk_type                   = "PD_SSD"
    disk_size                   = var.disk_size_gb
    disk_autoresize             = true
    disk_autoresize_limit       = var.disk_autoresize_limit_gb
    deletion_protection_enabled = true
    user_labels                 = var.labels

    ip_configuration {
      ipv4_enabled    = var.enable_public_ip
      private_network = var.network_id
      # TLS required; clients authenticate the server against server_ca_cert
      # (sslmode=verify-ca, REL-09 F3). Follow-up: Cloud SQL Go connector + client certs.
      ssl_mode                                      = "ENCRYPTED_ONLY"
      enable_private_path_for_google_cloud_services = true
      # No authorized networks: with a public IP (bootstrap only) the instance is still
      # reachable only through the IAM-checked Cloud SQL Auth Proxy.
    }

    backup_configuration {
      enabled                        = true
      start_time                     = var.backup_start_time
      location                       = var.region
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = var.pitr_days

      backup_retention_settings {
        retained_backups = var.retained_backups
        retention_unit   = "COUNT"
      }
    }

    maintenance_window {
      day          = 7 # Sunday
      hour         = 9 # 09:00 UTC = 03:00 America/Mexico_City
      update_track = "stable"
    }

    insights_config {
      query_insights_enabled  = true
      record_application_tags = false
      record_client_address   = false
    }

    # Slow statements are logged, but never their bind parameters (REL-09 F1): pgx uses
    # the extended protocol, and PostgreSQL would otherwise add a "parameters: $1 = ..."
    # line with emails, amounts and blind indexes to Cloud Logging. If a plan ever
    # rejects these two flags, drop log_min_duration_statement as well and rely on
    # Query Insights (normalized queries, no literals).
    database_flags {
      name  = "log_min_duration_statement"
      value = "1000"
    }

    database_flags {
      name  = "log_parameter_max_length"
      value = "0"
    }

    database_flags {
      name  = "log_parameter_max_length_on_error"
      value = "0"
    }
  }

  # Deleting the instance loses every backup with it (REL-09 F4). Tearing an
  # environment down needs this removed in code, reviewed, first.
  lifecycle {
    prevent_destroy = true
  }

  depends_on = [var.private_services_connection]
}

resource "google_sql_database" "app" {
  project  = var.project_id
  instance = google_sql_database_instance.this.name
  name     = var.database_name
  # A rename or a removal from code must never DROP DATABASE (REL-09 F4).
  deletion_policy = "ABANDON"

  lifecycle {
    prevent_destroy = true
  }
}
