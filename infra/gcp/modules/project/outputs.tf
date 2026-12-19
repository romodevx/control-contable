output "enabled_services" {
  description = "APIs enabled by this module; other modules depend on it."
  value       = [for s in google_project_service.this : s.service]
}

output "notification_channel_ids" {
  description = "Owner notification channels for alert policies in other modules (empty without alert_email)."
  value       = google_monitoring_notification_channel.owner_email[*].id
}
