output "network_id" {
  description = "Self link id of the VPC."
  value       = google_compute_network.this.id
}

output "network_name" {
  description = "Name of the VPC."
  value       = google_compute_network.this.name
}

output "run_subnet_name" {
  description = "Subnet Cloud Run uses for Direct VPC egress."
  value       = google_compute_subnetwork.run.name
}

output "private_services_connection" {
  description = "The private services connection; Cloud SQL depends on it."
  value       = google_service_networking_connection.private_services.id
}
