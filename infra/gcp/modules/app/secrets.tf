# Secret Manager: every secret env var the binaries read (backend/internal/platform/config),
# declared here and NEVER valued by Terraform. Values are added by hand with
# `gcloud secrets versions add <id> --data-file=-` (runbooks/deploy-gcp.md §4), so no
# secret value ever reaches the Terraform state or the repository.
#
# Each runtime service account gets secretAccessor on its own secrets only. The three
# DATABASE_URL secrets are separate because each workload logs in as its own role
# (api: cc_app, worker: cc_worker, migrate: cc_owner).
#
# ANTHROPIC_API_KEY is the one secret that is not an encryption key and is optional: the
# API starts without it (AI unavailable). Like every feature-gated secret it is referenced,
# and so listed in the `secret_ids` output, only while its feature is enabled.
#
# Retired keys of a rotation (X_PREVIOUS_KEY, ADR-0012) are not declared: they exist only
# while a rotation is in flight and are added per runbooks/key-rotation.md.

locals {
  secrets = {
    "api-database-url"        = { env = "DATABASE_URL", consumers = ["api"] }
    "worker-database-url"     = { env = "DATABASE_URL", consumers = ["worker"] }
    "migrate-database-url"    = { env = "MIGRATE_DATABASE_URL", consumers = ["migrate"] }
    "auth-email-pepper"       = { env = "AUTH_EMAIL_PEPPER", consumers = ["api"] }
    "auth-email-key"          = { env = "AUTH_EMAIL_KEY", consumers = ["api", "worker"] }
    "auth-code-key"           = { env = "AUTH_CODE_KEY", consumers = ["api"] }
    "auth-access-token-key"   = { env = "AUTH_ACCESS_TOKEN_KEY", consumers = ["api"] }
    "auth-outbox-key"         = { env = "AUTH_OUTBOX_KEY", consumers = ["api", "worker"] }
    "rfc-enc-key"             = { env = "RFC_ENC_KEY", consumers = ["api", "worker"] }
    "rfc-index-pepper"        = { env = "RFC_INDEX_PEPPER", consumers = ["api"] }
    "push-token-enc-key"      = { env = "PUSH_TOKEN_ENC_KEY", consumers = ["api", "worker"] }
    "push-token-index-pepper" = { env = "PUSH_TOKEN_INDEX_PEPPER", consumers = ["api", "worker"] }
    # Anthropic provider key (module_aiassist). Only the API calls Anthropic: the worker
    # loads no AI config (config.LoadWorker). The container and its accessor binding always
    # exist so the owner can add a version before enabling; the env var is injected only
    # when ai_enabled, because Cloud Run refuses a revision whose secret has no version.
    "anthropic-api-key" = { env = "ANTHROPIC_API_KEY", consumers = ["api"] }

    # RevenueCat and the restricted cc_webhook connection are referenced only after the
    # subscriptions owner supplies values and enables the module's infrastructure wiring.
    "api-webhook-database-url"          = { env = "SUBSCRIPTIONS_DATABASE_URL", consumers = ["api", "worker"] }
    "revenuecat-api-key"                = { env = "REVENUECAT_API_KEY", consumers = ["api", "worker"] }
    "revenuecat-webhook-auth"           = { env = "REVENUECAT_WEBHOOK_AUTH", consumers = ["api"] }
    "revenuecat-webhook-signing-secret" = { env = "REVENUECAT_WEBHOOK_SIGNING_SECRET", consumers = ["api"] }
  }

  # Secrets referenced by a workload only when their feature is enabled.
  gated_secrets = {
    "anthropic-api-key"                 = var.ai_enabled
    "api-webhook-database-url"          = var.subscriptions_enabled
    "revenuecat-api-key"                = var.subscriptions_enabled
    "revenuecat-webhook-auth"           = var.subscriptions_enabled
    "revenuecat-webhook-signing-secret" = var.subscriptions_enabled
  }

  # One (secret, consumer) pair per accessor binding.
  secret_access = merge([
    for id, s in local.secrets : {
      for c in s.consumers : "${id}/${c}" => { secret = id, consumer = c }
    }
  ]...)

  # env var name -> secret id, per workload.
  secret_env = {
    for w in ["api", "worker", "migrate"] : w => {
      for id, s in local.secrets : s.env => id
      if contains(s.consumers, w) && lookup(local.gated_secrets, id, true)
    }
  }
}

resource "google_secret_manager_secret" "this" {
  for_each  = local.secrets
  project   = var.project_id
  secret_id = "${var.name_prefix}-${each.key}"
  labels    = merge(var.labels, { consumer = join("-", each.value.consumers) })

  # Losing an encryption key crypto-shreds every row it sealed, and backups cannot bring
  # it back (REL-09 F4): both the provider and Terraform refuse to destroy these. The
  # owner also keeps an offline escrow copy (runbook §4).
  deletion_protection = true

  # Data residency: replicas only in the app's region.
  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }

  # A rename of name_prefix or of a key in local.secrets fails at plan instead of
  # deleting the secret and every version.
  lifecycle {
    prevent_destroy = true
  }
}

resource "google_secret_manager_secret_iam_member" "accessor" {
  for_each  = local.secret_access
  project   = var.project_id
  secret_id = google_secret_manager_secret.this[each.value.secret].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.runtime[each.value.consumer].email}"
}

# --- Database server CA (REL-09 F3) ------------------------------------------------------
# The instance's server CA certificate is public, so Terraform values this secret itself
# from the instance and keeps it current across CA rotations (next apply after a
# rotation). It is mounted as a file in every workload, and the DSNs use
# sslmode=verify-ca&sslrootcert=<db_ca_path>, which the binaries require outside dev.

resource "google_secret_manager_secret" "db_ca" {
  project   = var.project_id
  secret_id = "${var.name_prefix}-db-server-ca"
  labels    = merge(var.labels, { consumer = "api-worker-migrate" })

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }
}

resource "google_secret_manager_secret_version" "db_ca" {
  secret      = google_secret_manager_secret.db_ca.id
  secret_data = var.db_server_ca_cert
}

resource "google_secret_manager_secret_iam_member" "db_ca" {
  for_each  = local.workloads
  project   = var.project_id
  secret_id = google_secret_manager_secret.db_ca.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.runtime[each.key].email}"
}
