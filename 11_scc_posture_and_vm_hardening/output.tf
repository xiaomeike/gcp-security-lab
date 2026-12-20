output "hardened_vm_name" {
  value = google_compute_instance.vm_hardened.name
}

output "noncompliant_vm_name" {
  value = google_compute_instance.vm_noncompliant.name
}

output "hardened_vm_sa" {
  value = google_service_account.hardened_vm_sa.email
}

output "patch_deployment_id" {
  value = google_os_config_patch_deployment.monthly_hardening.patch_deployment_id
}

output "sha_custom_module_name" {
  value = google_scc_management_project_security_health_analytics_custom_module.no_public_ip_or_default_sa.name
}
