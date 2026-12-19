# Plan-only checks of the M7 secret and environment wiring. The Google provider is mocked;
# this test makes no GCP API calls.

mock_provider "google" {}

variables {
  project_id        = "test-project"
  region            = "northamerica-south1"
  name_prefix       = "cc-test"
  app_env           = "staging"
  create_workloads  = true
  network_name      = "net"
  subnet_name       = "subnet"
  db_server_ca_cert = "public-ca-placeholder"
}

run "subscriptions_disabled_by_default" {
  command = plan

  assert {
    condition     = length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name if startswith(e.name, "REVENUECAT_") || e.name == "SUBSCRIPTIONS_DATABASE_URL"]) == 0
    error_message = "No subscription configuration or secret references reach API while disabled."
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name if startswith(e.name, "REVENUECAT_") || e.name == "SUBSCRIPTIONS_DATABASE_URL"]) == 0
    error_message = "No subscription configuration or secret references reach worker while disabled."
  }

  assert {
    condition     = length([for id in output.secret_ids : id if strcontains(id, "revenuecat") || strcontains(id, "webhook-database")]) == 0
    error_message = "Subscription secrets do not gate workload creation while subscriptions are disabled."
  }
}

run "webhook_secrets_are_api_only_and_bindings_are_per_secret" {
  command = plan

  variables {
    subscriptions_enabled = true
    subscriptions_settings = {
      project_id            = "rc-project"
      accepted_environments = ["SANDBOX"]
      product_periods       = { cc_pro_monthly = "monthly", cc_pro_yearly = "yearly" }
      sandbox_allowed_users = ["keyed-hash-a"]
    }
  }

  assert {
    condition = toset([for key in keys(google_secret_manager_secret_iam_member.accessor) : key if strcontains(key, "revenuecat") || strcontains(key, "webhook-database")]) == toset([
      "api-webhook-database-url/api",
      "api-webhook-database-url/worker",
      "revenuecat-api-key/api",
      "revenuecat-api-key/worker",
      "revenuecat-webhook-auth/api",
      "revenuecat-webhook-signing-secret/api",
    ])
    error_message = "Every secret has its own binding per consumer; webhook credentials are API-only."
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name if e.name == "REVENUECAT_WEBHOOK_AUTH" || e.name == "REVENUECAT_WEBHOOK_SIGNING_SECRET"]) == 0
    error_message = "The worker must not receive either webhook secret."
  }

  assert {
    condition     = google_service_account.runtime["api"].account_id != google_service_account.runtime["worker"].account_id
    error_message = "API and worker must use different service accounts."
  }

  assert {
    condition     = length([for binding in google_project_iam_member.worker_fcm : binding.role if binding.role == "roles/secretmanager.secretAccessor"]) == 0
    error_message = "No project-level secretAccessor binding is allowed."
  }

  assert {
    condition     = contains([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name], "REVENUECAT_PRODUCT_PERIODS") && contains([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name], "REVENUECAT_PRODUCT_PERIODS")
    error_message = "Non-secret RevenueCat configuration is shared by the API and worker only when enabled."
  }
}
