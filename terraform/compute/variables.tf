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
  description = "Opcjonalny email konta serwisowego do podszywania się"
  type        = string
  default     = null
}

variable "subnet_name" {
  description = "Nazwa istniejącej podsieci z warstwy base"
  type        = string
  default     = "inkwell-subnet"
}

variable "pgdata_disk_name" {
  description = "Nazwa trwałego dysku Postgresa z warstwy base"
  type        = string
  default     = "inkwell-pgdata"
}

variable "machine_type" {
  description = "Typ maszyn wirtualnych klastra"
  type        = string
  default     = "e2-medium"
}

variable "image" {
  description = "Obraz systemu operacyjnego"
  type        = string
  default     = "projects/debian-cloud/global/images/family/debian-12"
}

variable "boot_disk_size_gb" {
  description = "Rozmiar dysku systemowego w GB"
  type        = number
  default     = 20
}

variable "nodes_service_account" {
  description = "Konto serwisowe przypisywane do maszyn klastra (puste = inkwell-nodes@<project_id>.iam.gserviceaccount.com)"
  type        = string
  default     = ""
}

variable "nodes" {
  description = "Definicja węzłów klastra k3s"
  type = map(object({
    role    = string
    ip_name = string
    pgdata  = bool
  }))
  default = {
    k3s-master = {
      role    = "k3s-master"
      ip_name = "inkwell-ip"
      pgdata  = true
    }
    k3s-worker-1 = {
      role    = "k3s-worker"
      ip_name = "inkwell-ip-worker-1"
      pgdata  = false
    }
    k3s-worker-2 = {
      role    = "k3s-worker"
      ip_name = "inkwell-ip-worker-2"
      pgdata  = false
    }
  }
}