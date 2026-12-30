output "network_name" {
  value = google_compute_network.vpc.name
}

output "subnet_name" {
  value = google_compute_subnetwork.subnet.name
}

output "static_ips" {
  description = "Zarezerwowane statyczne adresy IP węzłów"
  value       = { for k, v in google_compute_address.nodes : k => v.address }
}

output "backup_bucket" {
  value = google_storage_bucket.backups.name
}

output "pgdata_disk" {
  value = google_compute_disk.pgdata.name
}