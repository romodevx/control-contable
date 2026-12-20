# Plan-only checks that workload sizing, probes and timeouts come from variables (REL-1
# code-gate minors). The Google provider is mocked: no credentials and no GCP API call.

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

run "defaults_keep_the_launch_sizing" {
  command = plan

  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].timeout == "30s"
    error_message = "API revision timeout default stays 30s."
  }

  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].containers[0].startup_probe[0].failure_threshold == 15 && google_cloud_run_v2_service.api[0].template[0].containers[0].liveness_probe[0].period_seconds == 30
    error_message = "Probe defaults are the launch values."
  }

  assert {
    condition     = google_cloud_run_v2_job.migrate[0].template[0].template[0].timeout == "900s" && google_cloud_run_v2_job.migrate[0].template[0].template[0].containers[0].resources[0].limits.memory == "512Mi"
    error_message = "Migrate job defaults are 900s, 1 vCPU, 512Mi."
  }
}

run "sizing_is_configurable" {
  command = plan

  variables {
    api_timeout = "45s"
    api_startup_probe = {
      period_seconds    = 3
      timeout_seconds   = 3
      failure_threshold = 20
    }
    api_liveness_probe = {
      period_seconds    = 15
      timeout_seconds   = 5
      failure_threshold = 4
    }
    migrate_timeout = "1800s"
    migrate_cpu     = "2"
    migrate_memory  = "1Gi"
  }

  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].timeout == "45s"
    error_message = "api_timeout drives the revision timeout."
  }

  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].containers[0].startup_probe[0].failure_threshold == 20 && google_cloud_run_v2_service.api[0].template[0].containers[0].startup_probe[0].period_seconds == 3
    error_message = "api_startup_probe drives the startup probe."
  }

  assert {
    condition     = google_cloud_run_v2_service.api[0].template[0].containers[0].liveness_probe[0].timeout_seconds == 5 && google_cloud_run_v2_service.api[0].template[0].containers[0].liveness_probe[0].failure_threshold == 4
    error_message = "api_liveness_probe drives the liveness probe."
  }

  assert {
    condition     = google_cloud_run_v2_job.migrate[0].template[0].template[0].timeout == "1800s" && google_cloud_run_v2_job.migrate[0].template[0].template[0].containers[0].resources[0].limits.cpu == "2" && google_cloud_run_v2_job.migrate[0].template[0].template[0].containers[0].resources[0].limits.memory == "1Gi"
    error_message = "migrate_timeout, migrate_cpu and migrate_memory drive the job."
  }
}

run "request_timeout_below_revision_timeout" {
  command = plan

  variables {
    api_timeout = "10s"
  }

  expect_failures = [var.api_timeout]
}

# PR epic gate M3: probes and migrate sizing fail at plan, not at apply.
run "rejects_probe_timeout_above_period" {
  command = plan
  variables {
    api_startup_probe = { period_seconds = 2, timeout_seconds = 5, failure_threshold = 15 }
  }
  expect_failures = [var.api_startup_probe]
}

run "rejects_probe_zero_failure_threshold" {
  command = plan
  variables {
    api_liveness_probe = { period_seconds = 30, timeout_seconds = 3, failure_threshold = 0 }
  }
  expect_failures = [var.api_liveness_probe]
}

run "rejects_startup_probe_period_above_limit" {
  command = plan
  variables {
    api_startup_probe = { period_seconds = 300, timeout_seconds = 2, failure_threshold = 1 }
  }
  expect_failures = [var.api_startup_probe]
}

run "rejects_fractional_migrate_cpu" {
  command = plan
  variables {
    migrate_cpu = "0.5"
  }
  expect_failures = [var.migrate_cpu]
}

run "rejects_small_migrate_memory" {
  command = plan
  variables {
    migrate_memory = "256Mi"
  }
  expect_failures = [var.migrate_memory]
}

run "rejects_unitless_migrate_memory" {
  command = plan
  variables {
    migrate_memory = "1024"
  }
  expect_failures = [var.migrate_memory]
}
