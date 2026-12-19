output "instance_name" {
  description = "Cloud SQL instance name."
  value       = google_sql_database_instance.this.name
}

output "connection_name" {
  description = "project:region:instance, for the Auth Proxy."
  value       = google_sql_database_instance.this.connection_name
}

output "private_ip" {
  description = "Private IP the DATABASE_URL secrets point at."
  value       = google_sql_database_instance.this.private_ip_address
}

output "database_name" {
  description = "Application database name."
  value       = google_sql_database.app.name
}

output "server_ca_cert" {
  description = "PEM of the instance's server CA (public). Clients verify the server with it (sslmode=verify-ca)."
  value       = google_sql_database_instance.this.server_ca_cert[0].cert
}
