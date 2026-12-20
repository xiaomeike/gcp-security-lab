output "perimeter_name" {
    value = google_access_context_manager_service_perimeter.prod_perimeter.name
}

output "protected_bucket" {
    value = google_storage_bucket.sensitive_vault.url
}

output "restricted_vip_cidr" {
    value = google_compute_route.restricted_googleapis.dest_range
}

output "worker_service_account" {
    value = google_service_account.perimeter_worker.email
}