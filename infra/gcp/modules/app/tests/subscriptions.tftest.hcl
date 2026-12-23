# Plan-only checks of the M7 secret and environment wiring. The Google provider is mocked;
# this test makes no GCP API calls.

mock_provider "google" {}

variables {
  project_id        = "test-project"
  region            = "northamerica-south1"
  name_prefix       = "kt-test"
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

  assert {
    condition     = length(google_logging_metric.subscriptions) == 0 && length(google_monitoring_alert_policy.subscription_threshold) == 0 && length(google_monitoring_alert_policy.subscription_event) == 0 && length(google_monitoring_alert_policy.subscription_worker_absent) == 0
    error_message = "Subscription log metrics and alert policies must be absent while subscriptions are disabled."
  }
}

run "webhook_secrets_are_api_only_and_bindings_are_per_secret" {
  command = plan

  variables {
    subscriptions_enabled = true
    subscriptions_settings = {
      project_id            = "rc-project"
      accepted_environments = ["SANDBOX"]
      product_periods       = { kt_pro_monthly = "monthly", kt_pro_yearly = "yearly" }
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

  assert {
    condition = toset(keys(google_logging_metric.subscriptions)) == toset([
      "webhook_auth_failures", "events", "revenuecat_latency", "revenuecat_reads",
      "revenuecat_budget_spent", "revenuecat_circuit_state", "backlog_age", "sweep_lag",
      "sweep_mismatch", "transfers", "reconcile_heartbeat",
    ])
    error_message = "Every planned subscriptions log metric must exist when subscriptions are enabled."
  }

  assert {
    condition = alltrue([
      for metric in values(google_logging_metric.subscriptions) :
      !contains(keys(metric.label_extractors), "subscription_hash") && !contains(keys(metric.label_extractors), "user_hash")
    ])
    error_message = "No per-subscription or per-user metric label (security review M7 L3): keyed hashes stay in the log payload."
  }

  assert {
    condition     = length(google_monitoring_alert_policy.subscription_threshold["transfers"].conditions[0].condition_threshold[0].aggregations[0].group_by_fields) == 0
    error_message = "The transfers alert counts every transfer; it cannot group by a label that no longer exists."
  }

  assert {
    condition = toset(keys(google_monitoring_alert_policy.subscription_threshold)) == toset([
      "webhook_auth_failures", "revenuecat_latency", "reserved_or_total_budget_spent",
      "backlog_age", "sweep_lag", "transfers", "sync_budget_spent",
    ])
    error_message = "Every subscriptions threshold alert policy must exist when enabled."
  }

  assert {
    condition = toset(keys(google_monitoring_alert_policy.subscription_event)) == toset([
      "subscription_alias_conflict", "subscription_holder_conflict", "subscription_event_gave_up",
      "subscription_null_expiry", "subscription_sandbox_not_allowlisted", "subscription_sandbox_active",
      "revenuecat_circuit_open", "subscriptions_sweep_pro_revoked",
    ])
    error_message = "Every subscriptions log-match alert policy must exist when enabled."
  }

  assert {
    condition = alltrue([
      for metric in values(google_logging_metric.subscriptions) :
      strcontains(metric.filter, "${var.name_prefix}-api") && strcontains(metric.filter, "${var.name_prefix}-worker")
    ])
    error_message = "Subscription metrics must match both API and worker workloads."
  }

  assert {
    condition = alltrue([
      for key, policy in google_monitoring_alert_policy.subscription_event :
      key == "subscriptions_sweep_pro_revoked" ? strcontains(policy.conditions[0].condition_matched_log[0].filter, "jsonPayload.reason=\"pro_revoked\"") : true
    ])
    error_message = "The pro_revoked alert must filter on the exact mismatch reason."
  }

  assert {
    condition = alltrue([
      strcontains(google_monitoring_alert_policy.subscription_event["revenuecat_circuit_open"].conditions[0].condition_matched_log[0].filter, "jsonPayload.event=\"revenuecat_circuit_state\" AND jsonPayload.state=\"open\""),
      strcontains(google_monitoring_alert_policy.subscription_event["subscriptions_sweep_pro_revoked"].conditions[0].condition_matched_log[0].filter, "jsonPayload.event=\"subscriptions_sweep_mismatch\" AND jsonPayload.reason=\"pro_revoked\""),
      strcontains(google_monitoring_alert_policy.subscription_event["subscription_alias_conflict"].conditions[0].condition_matched_log[0].filter, "jsonPayload.event=\"subscription_alias_conflict\""),
    ])
    error_message = "Log-match alerts must match the backend's event names, not their own keys."
  }

  assert {
    condition = alltrue([
      for key in ["backlog_age", "sweep_lag"] :
      google_monitoring_alert_policy.subscription_threshold[key].conditions[0].condition_threshold[0].aggregations[0].per_series_aligner == "ALIGN_PERCENTILE_99"
    ])
    error_message = "Age alerts read DELTA distributions: ALIGN_MAX is for numeric series only."
  }

  assert {
    condition = alltrue([
      for key in ["backlog_age", "sweep_lag"] :
      contains(google_logging_metric.subscriptions[key].bucket_options[0].explicit_buckets[0].bounds, 900) &&
      contains(google_logging_metric.subscriptions[key].bucket_options[0].explicit_buckets[0].bounds, 86400) &&
      max(google_logging_metric.subscriptions[key].bucket_options[0].explicit_buckets[0].bounds...) > 86400
    ])
    error_message = "Age buckets must have the alert thresholds as edges and reach past 86400 s."
  }

  assert {
    condition     = length(google_monitoring_alert_policy.subscription_worker_absent) == 1 && strcontains(google_monitoring_alert_policy.subscription_worker_absent[0].conditions[0].condition_absent[0].filter, "subscriptions-reconcile_heartbeat")
    error_message = "A dead worker must alert through the heartbeat's absence."
  }

  assert {
    condition     = google_monitoring_alert_policy.subscription_threshold["sync_budget_spent"].conditions[0].condition_threshold[0].filter == "metric.type=\"logging.googleapis.com/user/${var.name_prefix}-subscriptions-revenuecat_budget_spent\" AND metric.labels.share = \"sync\""
    error_message = "Sync share exhaustion (T8) must alert."
  }

  assert {
    condition = alltrue([
      for policy in values(google_monitoring_alert_policy.subscription_event) :
      strcontains(policy.conditions[0].condition_matched_log[0].filter, "${var.name_prefix}-api") && strcontains(policy.conditions[0].condition_matched_log[0].filter, "${var.name_prefix}-worker")
    ])
    error_message = "Subscription event alerts must match both API and worker workloads."
  }
}
