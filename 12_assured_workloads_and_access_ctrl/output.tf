output "project_id" {
  value = var.project_id
}

output "assured_workload_id" {
  description = "Resource name of the Assured Workloads environment (if enabled)."
  value       = var.enable_assured_workload ? google_assured_workloads_workload.sovereign_enclave[0].name : "skipped (enable_assured_workload=false)"
}

output "resource_location_policy" {
  description = "Enforced Org Policy resource location allowlist."
  value       = var.enable_org_policy_location ? var.resource_location_allowlist : ["skipped"]
}

output "access_approval_emails" {
  description = "Notification emails configured for Access Approval requests."
  value       = var.enable_access_approval ? google_project_access_approval_settings.lab12_approval[0].notification_emails : ["skipped"]
}

output "axt_log_bucket" {
  description = "Regional log bucket capturing Access Transparency & Access Approval events."
  value       = google_logging_project_bucket_config.axt_bucket.bucket_id
}
