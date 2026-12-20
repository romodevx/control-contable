# APIs every environment needs. The bootstrap (runbook §1) enables only what Terraform
# itself needs to start; everything else is declared here.

locals {
  # REL-09 I5: automatic vulnerability scanning of every image pushed to Artifact
  # Registry (OS packages and Go modules). Only the registry project needs it; the
  # deploy workflow refuses an image with CRITICAL findings (runbook §6).
  scanning_services = var.enable_container_scanning ? [
    "containeranalysis.googleapis.com",
    "containerscanning.googleapis.com",
  ] : []
}

resource "google_project_service" "this" {
  for_each = toset(concat([
    "artifactregistry.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "run.googleapis.com",
    "secretmanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "sqladmin.googleapis.com",
    "sts.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ], local.scanning_services, var.extra_services))
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Who read key material (REL-09 I3, ASVS V16.3): Secret Manager data-access logs. Admin
# Activity logs (create, IAM, destroy) are always on and need no configuration.
resource "google_project_iam_audit_config" "secret_manager" {
  project = var.project_id
  service = "secretmanager.googleapis.com"

  audit_log_config {
    log_type = "DATA_READ"
  }

  depends_on = [google_project_service.this]
}

# REL-09 F8: changing a Cloud SQL user (the `postgres` break-glass password above all)
# is rare and always deliberate; every occurrence pages the owner.
resource "google_monitoring_notification_channel" "owner_email" {
  count        = var.alert_email == "" ? 0 : 1
  project      = var.project_id
  display_name = "Owner email"
  type         = "email"
  labels = {
    email_address = var.alert_email
  }

  depends_on = [google_project_service.this]
}

resource "google_monitoring_alert_policy" "cloudsql_users_changed" {
  project      = var.project_id
  display_name = "Cloud SQL user created, changed or deleted"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "cloudsql.users.* in Admin Activity audit logs"
    condition_matched_log {
      filter = join(" AND ", [
        "logName=\"projects/${var.project_id}/logs/cloudaudit.googleapis.com%2Factivity\"",
        "protoPayload.serviceName=\"cloudsql.googleapis.com\"",
        "protoPayload.methodName=~\"^cloudsql\\.users\\.(create|update|delete)$\"",
      ])
      label_extractors = {
        principal = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
        method    = "EXTRACT(protoPayload.methodName)"
      }
    }
  }

  alert_strategy {
    notification_rate_limit {
      period = "300s"
    }
    auto_close = "1800s"
  }

  documentation {
    content   = "A Cloud SQL user was created, changed or deleted (method and principal in the labels). Expected only during runbooks/deploy-gcp.md §3.2 or §9 (break-glass). Anything else: treat as an incident."
    mime_type = "text/markdown"
  }

  notification_channels = google_monitoring_notification_channel.owner_email[*].id

  depends_on = [google_project_service.this]
}
