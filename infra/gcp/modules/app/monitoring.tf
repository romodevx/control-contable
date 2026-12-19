# module_aiassist log alerts (runbooks/aiassist.md). Log-match policies on the API's
# structured logs: no log-based metric is needed, and they exist only when ai_enabled, so
# an environment with AI off carries no AI alert (and no noise from the startup
# ai_provider_key_missing ERROR it logs on every cold start).

locals {
  ai_log_alerts = var.ai_enabled ? {
    ai_global_cost_cap_reached = {
      severity = "CRITICAL"
      title    = "AI global daily cost cap reached"
      doc      = "Every AI call is refused (503) until the next America/Mexico_City midnight. Check `SELECT * FROM ai_daily_spend ORDER BY day DESC LIMIT 7;` for abuse or a price/reservation error before raising `ai_settings.global_daily_cost_cap_micro_usd` (owner review). runbooks/aiassist.md, Daily cost ceilings."
    }
    ai_metering_failed = {
      severity = "CRITICAL"
      title    = "AI usage metering failed"
      doc      = "A billable provider call may not be in the usage ledger, so the cost caps undercount. Check database health and RLS/transaction errors. Never log document contents, prompts or provider responses while diagnosing. runbooks/aiassist.md, Metering alerts."
    }
    ai_circuit_opened = {
      severity = "WARNING"
      title    = "AI provider circuit opened"
      doc      = "Consecutive Anthropic failures; AI calls answer 503 for the cooldown. Check status.anthropic.com, the key (401/403), the Console spend limit, and rate limits. runbooks/aiassist.md, Provider circuit breaker."
    }
    ai_provider_key_missing = {
      severity = "ERROR"
      title    = "AI enabled but ANTHROPIC_API_KEY is missing"
      doc      = "ai_enabled is true but the API started without a key: every AI call answers 503. Add a secret version and roll a new revision. runbooks/aiassist.md, Enable AI."
    }
  } : {}
}

resource "google_monitoring_alert_policy" "ai_event" {
  for_each     = local.ai_log_alerts
  project      = var.project_id
  display_name = "${var.name_prefix}: ${each.value.title}"
  combiner     = "OR"
  severity     = each.value.severity

  conditions {
    display_name = "event=${each.key} in ${var.name_prefix}-api logs"
    condition_matched_log {
      filter = join(" AND ", [
        "resource.type=\"cloud_run_revision\"",
        "resource.labels.service_name=\"${var.name_prefix}-api\"",
        "jsonPayload.event=\"${each.key}\"",
      ])
      label_extractors = {
        revision = "EXTRACT(resource.labels.revision_name)"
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
    content   = each.value.doc
    mime_type = "text/markdown"
  }

  notification_channels = var.alert_notification_channels
}
