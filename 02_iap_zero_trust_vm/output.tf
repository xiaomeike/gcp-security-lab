output "vm_name" {
    value = google_compute_instance.private_vm.name
}

output "vm_zone" {
    value = google_compute_instance.private_vm.zone
}

output "vm_internal_ip" {
    value = google_compute_instance.private_vm.network_interface[0].network_ip
}

output "lb_ip_address" {
    value = google_compute_global_address.iap_lb_ip.address
}

output "iap_backend_service" {
    value = google_compute_backend_service.iap_backend.name
}

output "ssh_command" {
    value = "gcloud compute ssh ${google_compute_instance.private_vm.name} --zone=${var.zone} --tunnel-through-iap"
}
