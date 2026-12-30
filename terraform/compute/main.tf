locals {
  nodes_sa = var.nodes_service_account != "" ? var.nodes_service_account : "inkwell-nodes@${var.project_id}.iam.gserviceaccount.com"
}

data "google_compute_subnetwork" "main" {
  name   = var.subnet_name
  region = var.region
}

data "google_compute_address" "nodes" {
  for_each = var.nodes

  name   = each.value.ip_name
  region = var.region
}

data "google_compute_disk" "pgdata" {
  name = var.pgdata_disk_name
  zone = var.zone
}

resource "google_compute_instance" "nodes" {
  for_each = var.nodes

  name         = each.key
  machine_type = var.machine_type
  zone         = var.zone

  labels = {
    project = "inkwell"
    role    = each.value.role
  }

  metadata = {
    enable-oslogin = "TRUE"
  }

  boot_disk {
    auto_delete = true
    initialize_params {
      image = var.image
      size  = var.boot_disk_size_gb
    }
  }

  dynamic "attached_disk" {
    for_each = each.value.pgdata ? [1] : []
    content {
      source      = data.google_compute_disk.pgdata.self_link
      device_name = "pgdata"
    }
  }

  network_interface {
    subnetwork = data.google_compute_subnetwork.main.self_link

    access_config {
      nat_ip = data.google_compute_address.nodes[each.key].address
    }
  }

  service_account {
    email  = local.nodes_sa
    scopes = ["https://www.googleapis.com/auth/devstorage.read_write"]
  }

  # Chroni przed niepotrzebnym odtworzeniem VM po wydaniu nowej wersji obrazu w rodzinie debian-12
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image]
  }
}