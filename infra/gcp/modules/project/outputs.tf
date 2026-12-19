output "enabled_services" {
  description = "APIs enabled by this module; other modules depend on it."
  value       = [for s in google_project_service.this : s.service]
}
