output "instances" {
  description = "Adresy IP i role utworzonych węzłów klastra"
  value = {
    for name, vm in google_compute_instance.nodes : name => {
      role        = vm.labels["role"]
      external_ip = vm.network_interface[0].access_config[0].nat_ip
      internal_ip = vm.network_interface[0].network_ip
    }
  }
}