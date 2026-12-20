# module_subscriptions metrics and alerts (runbooks/subscriptions.md, Alerts; M7-4.5),
# from the backend's structured log lines (jsonPayload.event). They exist only when the
# module is enabled. Cloud Logging names worker pool resources as cloud_run_workerpool /
# workerpool_name (the Monitoring API spells them cloud_run_worker_pool / worker_pool_name).
locals {
  subscriptions_workload_filter = "(resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${var.name_prefix}-api\") OR (resource.type=\"cloud_run_workerpool\" AND resource.labels.workerpool_name=\"${var.name_prefix}-worker\")"

  subscriptions_age_bounds = [60, 300, 600, 900, 1800, 3600, 21600, 43200, 86400, 172800, 604800]

  subscriptions_metric_specs = {
    webhook_auth_failures = {
      event  = "webhook_auth_failed"
      labels = { reason = "EXTRACT(jsonPayload.reason)" }
    }
    events = {
      event = "subscription_event_outcome"
      labels = {
        type    = "EXTRACT(jsonPayload.type)"
        outcome = "EXTRACT(jsonPayload.outcome)"
      }
    }
    revenuecat_latency = {
      event      = "revenuecat_read"
      labels     = { purpose = "EXTRACT(jsonPayload.purpose)", result = "EXTRACT(jsonPayload.result)" }
      value_type = "DISTRIBUTION"
      value      = "EXTRACT(jsonPayload.latency_ms)"
    }
    revenuecat_reads = {
      event  = "revenuecat_read"
      labels = { purpose = "EXTRACT(jsonPayload.purpose)", result = "EXTRACT(jsonPayload.result)" }
    }
    revenuecat_budget_spent = {
      event  = "revenuecat_budget_spent"
      labels = { share = "EXTRACT(jsonPayload.share)", purpose = "EXTRACT(jsonPayload.purpose)" }
    }
    revenuecat_circuit_state = {
      event  = "revenuecat_circuit_state"
      labels = { state = "EXTRACT(jsonPayload.state)" }
    }
    # Ages in seconds, explicit bounds so each alert threshold (900 s, 86400 s) is a
    # bucket edge: the p99 of a period crosses it exactly when a run reports past it.
    backlog_age = {
      event      = "subscriptions_reconcile_run"
      value_type = "DISTRIBUTION"
      value      = "EXTRACT(jsonPayload.backlog_oldest_age_seconds)"
      bounds     = local.subscriptions_age_bounds
    }
    sweep_lag = {
      event      = "subscriptions_reconcile_run"
      value_type = "DISTRIBUTION"
      value      = "EXTRACT(jsonPayload.sweep_lag_seconds)"
      bounds     = local.subscriptions_age_bounds
    }
    reconcile_heartbeat = {
      event = "subscriptions_reconcile_heartbeat"
    }
    sweep_mismatch = {
      event  = "subscriptions_sweep_mismatch"
      labels = { reason = "EXTRACT(jsonPayload.reason)" }
    }
    # No per-subscription label (security review M7 L3): the keyed subscription_hash
    # stays in the log line for the investigation, never in a metric series.
    transfers = {
      event = "subscription_transfer"
    }
  }

  subscriptions_threshold_alerts = {
    webhook_auth_failures = {
      metric     = "webhook_auth_failures"
      title      = "Subscription webhook authentication failures"
      severity   = "ERROR"
      filter     = ""
      duration   = "300s"
      aligner    = "ALIGN_SUM"
      reducer    = "REDUCE_SUM"
      threshold  = 20
      comparison = "COMPARISON_GT"
      doc        = "More than 20 RevenueCat webhook authentication failures occurred in five minutes. Check webhook authentication configuration and provider delivery. Never log webhook secrets, user ids or request payloads. runbooks/subscriptions.md, Alerts."
    }
    revenuecat_latency = {
      metric     = "revenuecat_latency"
      title      = "RevenueCat read latency is high"
      severity   = "WARNING"
      filter     = ""
      duration   = "600s"
      aligner    = "ALIGN_PERCENTILE_95"
      threshold  = 1500
      comparison = "COMPARISON_GT"
      doc        = "The p95 RevenueCat read latency exceeded 1500 ms over ten minutes. Check RevenueCat status and the circuit state. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    reserved_or_total_budget_spent = {
      metric     = "revenuecat_budget_spent"
      title      = "Reserved or total RevenueCat budget spent"
      severity   = "WARNING"
      filter     = "(metric.labels.share = \"reserved\" OR metric.labels.share = \"total\")"
      duration   = "600s"
      aligner    = "ALIGN_SUM"
      threshold  = 10
      comparison = "COMPARISON_GT"
      doc        = "The shared budget refused more than ten reserved or total tokens in ten minutes. runbooks/subscriptions.md, Alerts."
    }
    sync_budget_spent = {
      metric     = "revenuecat_budget_spent"
      title      = "RevenueCat sync share exhausted"
      severity   = "WARNING"
      filter     = "metric.labels.share = \"sync\""
      duration   = "600s"
      aligner    = "ALIGN_SUM"
      threshold  = 100
      comparison = "COMPARISON_GT"
      doc        = "The shared budget refused more than 100 app-sync tokens in ten minutes (threat model T8): a sync flood, possibly many fresh trial accounts. Apps get 429 and keep their status. Check signups and syncs per user. runbooks/subscriptions.md, Alerts."
    }
    backlog_age = {
      metric     = "backlog_age"
      title      = "Subscription backlog is older than 15 minutes"
      severity   = "ERROR"
      filter     = ""
      duration   = "900s"
      aligner    = "ALIGN_PERCENTILE_99"
      threshold  = 900
      comparison = "COMPARISON_GT"
      doc        = "The oldest subscription reconciliation backlog item is older than 15 minutes. Check worker health, database capacity and reconciliation progress. runbooks/subscriptions.md, Alerts."
    }
    sweep_lag = {
      metric     = "sweep_lag"
      title      = "Subscription sweep is more than 24 hours behind"
      severity   = "ERROR"
      filter     = ""
      duration   = "0s"
      aligner    = "ALIGN_PERCENTILE_99"
      threshold  = 86400
      comparison = "COMPARISON_GT"
      doc        = "An active pro entitlement may not have been re-read within 24 hours. Check worker scheduling and RevenueCat access. runbooks/subscriptions.md, Alerts."
    }
    transfers = {
      metric     = "transfers"
      title      = "Subscription transfers above the daily baseline"
      severity   = "WARNING"
      filter     = ""
      duration   = "86400s"
      aligner    = "ALIGN_SUM"
      reducer    = "REDUCE_SUM"
      threshold  = 2
      comparison = "COMPARISON_GT"
      doc        = "More than two subscription transfers were observed in 24 hours. Group the subscription_transfer log lines by jsonPayload.subscription_hash (a 32-hex keyed hash, not a store id) to find one purchase bouncing between accounts, then review provider transfer behavior. Never log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
  }

  # Log-match alerts: event is the log line's jsonPayload.event (the backend's
  # alertEvent names); filter_extra narrows a shared event to one state or reason.
  subscriptions_event_alerts = {
    subscription_alias_conflict = {
      event        = "subscription_alias_conflict"
      severity     = "CRITICAL"
      title        = "Subscription alias conflict"
      filter_extra = ""
      doc          = "A RevenueCat alias maps to conflicting accounts. Investigate the account and alias mapping using approved internal procedures; do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscription_holder_conflict = {
      event        = "subscription_holder_conflict"
      severity     = "ERROR"
      title        = "Subscription holder conflict"
      filter_extra = ""
      doc          = "A subscription holder conflict needs investigation. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscription_event_gave_up = {
      event        = "subscription_event_gave_up"
      severity     = "ERROR"
      title        = "Subscription event processing gave up"
      filter_extra = ""
      doc          = "A subscription event exhausted processing attempts. Check worker and database health, then follow the subscription recovery procedure. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscription_null_expiry = {
      event        = "subscription_null_expiry"
      severity     = "ERROR"
      title        = "Subscription event has null expiry"
      filter_extra = ""
      doc          = "A subscription event has no expiry value. Check provider data and event handling. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscription_sandbox_not_allowlisted = {
      event        = "subscription_sandbox_not_allowlisted"
      severity     = "CRITICAL"
      title        = "Sandbox subscription was not allowlisted"
      filter_extra = ""
      doc          = "A sandbox subscription reached a non-allowlisted account. Verify environment configuration and entitlement state. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscription_sandbox_active = {
      event        = "subscription_sandbox_active"
      severity     = "WARNING"
      title        = "Allowlisted sandbox entitlement is active in production"
      filter_extra = ""
      doc          = "An allowlisted reviewer received pro from a sandbox entitlement in production. Verify this is expected and remains limited to the allowlist. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    revenuecat_circuit_open = {
      event        = "revenuecat_circuit_state"
      severity     = "ERROR"
      title        = "RevenueCat circuit is open"
      filter_extra = "jsonPayload.state=\"open\""
      doc          = "The RevenueCat circuit is open and calls may be refused. Check provider status, credentials and read latency. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
    subscriptions_sweep_pro_revoked = {
      event        = "subscriptions_sweep_mismatch"
      severity     = "CRITICAL"
      title        = "Subscription sweep revoked pro"
      filter_extra = "jsonPayload.reason=\"pro_revoked\""
      doc          = "The reconciliation sweep detected a lost pro revocation. Confirm the entitlement state and investigate the provider event/reconciliation path. Do not log user ids or payloads. runbooks/subscriptions.md, Alerts."
    }
  }
}

resource "google_logging_metric" "subscriptions" {
  for_each = { for key, value in local.subscriptions_metric_specs : key => value if var.subscriptions_enabled }

  project     = var.project_id
  name        = "${var.name_prefix}-subscriptions-${each.key}"
  description = "Subscriptions ${each.key} log-based metric."
  filter      = "(${local.subscriptions_workload_filter}) AND jsonPayload.event=\"${each.value.event}\""
  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = try(each.value.value_type, "INT64")
    unit        = each.key == "revenuecat_latency" ? "ms" : (try(each.value.value_type, "") == "DISTRIBUTION" ? "s" : "1")
    dynamic "labels" {
      for_each = try(each.value.labels, {})
      content {
        key         = labels.key
        value_type  = "STRING"
        description = "Subscription event ${labels.key}."
      }
    }
  }
  label_extractors = try(each.value.labels, {})
  value_extractor  = try(each.value.value, null)
  # Latency: exponential, 1 ms to 65 s. Ages: the explicit bounds above.
  dynamic "bucket_options" {
    for_each = try(each.value.value_type, "") == "DISTRIBUTION" && try(each.value.bounds, null) == null ? [1] : []
    content {
      exponential_buckets {
        num_finite_buckets = 16
        growth_factor      = 2
        scale              = 1
      }
    }
  }
  dynamic "bucket_options" {
    for_each = try(each.value.bounds, null) == null ? [] : [each.value.bounds]
    content {
      explicit_buckets {
        bounds = bucket_options.value
      }
    }
  }
}

resource "google_monitoring_alert_policy" "subscription_threshold" {
  for_each = { for key, value in local.subscriptions_threshold_alerts : key => value if var.subscriptions_enabled }

  project      = var.project_id
  display_name = "${var.name_prefix}: ${each.value.title}"
  combiner     = "OR"
  severity     = each.value.severity
  conditions {
    display_name = each.value.title
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${var.name_prefix}-subscriptions-${each.value.metric}\"${each.value.filter == "" ? "" : " AND ${each.value.filter}"}"
      duration        = each.value.duration
      comparison      = each.value.comparison
      threshold_value = each.value.threshold
      aggregations {
        alignment_period     = each.value.duration == "0s" ? "60s" : each.value.duration
        per_series_aligner   = each.value.aligner
        cross_series_reducer = try(each.value.reducer, null)
        group_by_fields      = try(each.value.group_by, [])
      }
    }
  }
  alert_strategy {
    notification_rate_limit { period = "300s" }
    auto_close = "1800s"
  }
  documentation {
    content   = each.value.doc
    mime_type = "text/markdown"
  }
  notification_channels = var.alert_notification_channels
  depends_on            = [google_logging_metric.subscriptions]
}

# A dead worker writes no lines, so no other subscriptions alert can fire: alert on the
# absence of the per-run heartbeat (one every 5 min) for 15 min.
resource "google_monitoring_alert_policy" "subscription_worker_absent" {
  count = var.subscriptions_enabled ? 1 : 0

  project      = var.project_id
  display_name = "${var.name_prefix}: Subscriptions reconcile worker is not running"
  combiner     = "OR"
  severity     = "ERROR"
  conditions {
    display_name = "no subscriptions_reconcile_heartbeat for 15 min"
    condition_absent {
      filter   = "metric.type=\"logging.googleapis.com/user/${var.name_prefix}-subscriptions-reconcile_heartbeat\""
      duration = "900s"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }
  alert_strategy {
    auto_close = "1800s"
  }
  documentation {
    content   = "The worker logged no subscriptions_reconcile_heartbeat for 15 minutes: it is down or the job is stuck, and no backlog, sweep or refund alert can fire meanwhile. Check the worker pool's logs and revisions. runbooks/subscriptions.md, Alerts."
    mime_type = "text/markdown"
  }
  notification_channels = var.alert_notification_channels
  depends_on            = [google_logging_metric.subscriptions]
}

resource "google_monitoring_alert_policy" "subscription_event" {
  for_each = { for key, value in local.subscriptions_event_alerts : key => value if var.subscriptions_enabled }

  project      = var.project_id
  display_name = "${var.name_prefix}: ${each.value.title}"
  combiner     = "OR"
  severity     = each.value.severity
  conditions {
    display_name = "event=${each.value.event}"
    condition_matched_log {
      filter           = "(${local.subscriptions_workload_filter}) AND jsonPayload.event=\"${each.value.event}\"${each.value.filter_extra == "" ? "" : " AND ${each.value.filter_extra}"}"
      label_extractors = {}
    }
  }
  alert_strategy {
    notification_rate_limit { period = "300s" }
    auto_close = "1800s"
  }
  documentation {
    content   = each.value.doc
    mime_type = "text/markdown"
  }
  notification_channels = var.alert_notification_channels
}
