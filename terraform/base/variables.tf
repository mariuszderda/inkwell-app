variable "project_id" {
  description = "ID projektu GCP"
  type        = string
  default     = "devops-automation-514010"
}

variable "region" {
  description = "Region GCP"
  type        = string
  default     = "europe-central2"
}

variable "zone" {
  description = "Strefa GCP"
  type        = string
  default     = "europe-central2-a"
}

variable "impersonate_service_account" {
  description = "Opcjonalny email konta serwisowego do podszywania się (OS Login / brak kluczy JSON)"
  type        = string
  default     = null
}

variable "network_name" {
  description = "Nazwa sieci VPC"
  type        = string
  default     = "inkwell-vpc"
}

variable "subnet_name" {
  description = "Nazwa podsieci"
  type        = string
  default     = "inkwell-subnet"
}

variable "subnet_cidr" {
  description = "Zakres CIDR podsieci"
  type        = string
  default     = "10.10.0.0/24"
}

variable "admin_cidrs" {
  description = "Adresy IP zespołu z dostępem do SSH (22) i API k3s (6443)"
  type        = list(string)
  default = [
    "46.112.84.139/32",
    "91.150.215.249/32",
    "77.222.229.186/32",
  ]
}

variable "public_ports" {
  description = "Porty otwarte publicznie (HTTP/HTTPS)"
  type        = list(string)
  default     = ["80", "443"]
}

variable "static_ip_names" {
  description = "Mapa logicznych nazw węzłów na nazwy statycznych adresów IP"
  type        = map(string)
  default = {
    k3s-master   = "inkwell-ip"
    k3s-worker-1 = "inkwell-ip-worker-1"
    k3s-worker-2 = "inkwell-ip-worker-2"
  }
}

variable "backup_bucket_name" {
  description = "Nazwa bucketu GCS na backupy (puste = <project_id>-inkwell-backups)"
  type        = string
  default     = ""
}

variable "pgdata_disk_name" {
  description = "Nazwa trwałego dysku Postgresa"
  type        = string
  default     = "inkwell-pgdata"
}

variable "pgdata_size_gb" {
  description = "Rozmiar dysku Postgresa w GB"
  type        = number
  default     = 10
}

variable "vpc_peerings" {
  description = "Opcjonalne peeringi VPC do innych projektów (np. monitoring/Wazuh)"
  type = map(object({
    peer_project = string
    peer_network = string
  }))
  default = {}
}