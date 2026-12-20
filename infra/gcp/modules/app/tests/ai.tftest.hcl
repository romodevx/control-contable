# Plan-only checks of the module_aiassist wiring (REL-2). The Google provider is mocked:
# no credentials and no GCP API call. Run: terraform -chdir=infra/gcp/modules/app init
# -backend=false && terraform -chdir=infra/gcp/modules/app test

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

run "ai_disabled_by_default" {
  command = plan

  assert {
    condition     = !contains([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name], "ANTHROPIC_API_KEY")
    error_message = "ANTHROPIC_API_KEY must not be referenced while ai_enabled is false (Cloud Run refuses a secret with no version)."
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name if startswith(e.name, "AI_")]) == 0
    error_message = "No AI_* env while ai_enabled is false."
  }

  assert {
    condition     = length(google_monitoring_alert_policy.ai_event) == 0
    error_message = "No AI alerts while ai_enabled is false."
  }

  assert {
    condition     = google_secret_manager_secret.this["anthropic-api-key"].secret_id == "cc-test-anthropic-api-key"
    error_message = "The key secret container exists even with AI off."
  }

  assert {
    condition     = !contains(output.secret_ids, "cc-test-anthropic-api-key")
    error_message = "The optional key must not gate create_workloads."
  }
}

run "key_access_is_api_only" {
  command = plan

  assert {
    condition     = contains(keys(google_secret_manager_secret_iam_member.accessor), "anthropic-api-key/api")
    error_message = "The API service account reads the key."
  }

  assert {
    condition     = length([for k in keys(google_secret_manager_secret_iam_member.accessor) : k if startswith(k, "anthropic-api-key/") && k != "anthropic-api-key/api"]) == 0
    error_message = "Only the API service account reads the key (the worker never calls Anthropic)."
  }

  assert {
    condition     = !contains([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name], "ANTHROPIC_API_KEY")
    error_message = "The worker never gets the key."
  }
}

run "ai_enabled_defaults" {
  command = plan

  variables {
    ai_enabled = true
  }

  assert {
    condition     = contains([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name], "ANTHROPIC_API_KEY")
    error_message = "ANTHROPIC_API_KEY is injected as a secret reference when ai_enabled."
  }

  assert {
    condition = { for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.name => e.value if startswith(e.name, "AI_") } == {
      AI_EXTRACT_MODEL                   = "claude-haiku-5-5"
      AI_ESCALATION_MODEL                = "claude-sonnet-5-5"
      AI_PER_MINUTE_CALL_LIMIT           = "6"
      AI_TRIAL_DAILY_CALL_LIMIT          = "30"
      AI_PAID_DAILY_CALL_LIMIT           = "100"
      AI_USER_DAILY_COST_CAP_MICRO_USD   = "500000"
      AI_GLOBAL_DAILY_COST_CAP_MICRO_USD = "20000000"
      AI_CIRCUIT_FAILURE_THRESHOLD       = "5"
      AI_CIRCUIT_COOLDOWN                = "1m"
      AI_PROVIDER_REQUIRED               = "true"
    }
    error_message = "AI_* env must equal the backend defaults, with AI_PRICES omitted."
  }

  assert {
    condition     = one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value if e.name == "AI_PROVIDER_REQUIRED"]) == "true"
    error_message = "ai_enabled must set AI_PROVIDER_REQUIRED=true on the API, so a missing key logs at ERROR (FOLLOW-UPS, QA note 2)."
  }

  assert {
    condition     = toset(keys(google_monitoring_alert_policy.ai_event)) == toset(["ai_global_cost_cap_reached", "ai_metering_failed", "ai_circuit_opened", "ai_provider_key_missing"])
    error_message = "One log alert per AI event."
  }

  assert {
    condition = alltrue([
      for event, policy in google_monitoring_alert_policy.ai_event :
      strcontains(policy.conditions[0].condition_matched_log[0].filter, "jsonPayload.event=\"${event}\"") &&
      strcontains(policy.conditions[0].condition_matched_log[0].filter, "resource.labels.service_name=\"cc-test-api\"")
    ])
    error_message = "Each AI alert must match its event name on the API service."
  }

  assert {
    condition     = contains(output.secret_ids, "cc-test-anthropic-api-key")
    error_message = "Once referenced by the API, the key needs a version before create_workloads (Cloud Run refuses a secret with none)."
  }

  assert {
    condition     = !contains([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name], "ANTHROPIC_API_KEY")
    error_message = "The worker never gets the key while AI is enabled."
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_worker_pool.worker[0].template[0].containers[0].env : e.name if startswith(e.name, "AI_")]) == 0
    error_message = "The worker never gets AI_* env while AI is enabled."
  }

  assert {
    condition     = length([for e in google_cloud_run_v2_job.migrate[0].template[0].template[0].containers[0].env : e.name if e.name == "ANTHROPIC_API_KEY" || startswith(e.name, "AI_")]) == 0
    error_message = "The migrate job never gets the key or AI_* env."
  }
}

run "ai_prices_override_is_plain_json" {
  command = plan

  variables {
    ai_enabled = true
    ai_settings = {
      prices = {
        "claude-haiku-5-5"  = { input = 100000, output = 500000, cache_read = 10000, cache_write = 125000 }
        "claude-sonnet-5-5" = { input = 2000000, output = 10000000, cache_read = 100000, cache_write = 2500000 }
      }
    }
  }

  assert {
    condition     = strcontains(one([for e in google_cloud_run_v2_service.api[0].template[0].containers[0].env : e.value if e.name == "AI_PRICES"]), "\"output\":10000000")
    error_message = "AI_PRICES must encode integers without exponents (Go decodes them into int64)."
  }
}

run "rejects_global_cap_below_user_cap" {
  command = plan
  variables {
    ai_settings = { user_daily_cost_cap_micro_usd = 1000000, global_daily_cost_cap_micro_usd = 500000 }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_non_positive_limit" {
  command = plan
  variables {
    ai_settings = { per_minute_call_limit = 0 }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_fractional_cap" {
  command = plan
  variables {
    ai_settings = { user_daily_cost_cap_micro_usd = 0.5 }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_zero_cooldown" {
  command = plan
  variables {
    ai_settings = { circuit_cooldown = "0s" }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_unpriced_model" {
  command = plan
  variables {
    ai_settings = { extract_model = "claude-other" }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_prices_missing_model" {
  command = plan
  variables {
    ai_settings = {
      prices = {
        "claude-haiku-5-5" = { input = 1, output = 1, cache_read = 1, cache_write = 1 }
      }
    }
  }
  expect_failures = [var.ai_settings]
}

run "rejects_negative_price" {
  command = plan
  variables {
    ai_settings = {
      prices = {
        "claude-haiku-5-5"  = { input = -1, output = 1, cache_read = 1, cache_write = 1 }
        "claude-sonnet-5-5" = { input = 1, output = 1, cache_read = 1, cache_write = 1 }
      }
    }
  }
  expect_failures = [var.ai_settings]
}
