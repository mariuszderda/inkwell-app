locals {
  backup_bucket_name = var.backup_bucket_name != "" ? var.backup_bucket_name : "${var.project_id}-inkwell-backups"
}

resource "google_compute_address" "nodes" {
  for_each = var.static_ip_names

  name         = each.value
  region       = var.region
  address_type = "EXTERNAL"

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_storage_bucket" "backups" {
  name          = local.backup_bucket_name
  location      = upper(var.region)
  storage_class = "STANDARD"

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      age = 14
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_compute_disk" "pgdata" {
  name = var.pgdata_disk_name
  zone = var.zone
  size = var.pgdata_size_gb
  type = "pd-balanced"

  lifecycle {
    prevent_destroy = true
  }
}