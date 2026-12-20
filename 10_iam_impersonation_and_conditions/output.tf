output "bucket_name" {
  value = google_storage_bucket.vault.name
}

output "sa_hop_a_email" {
  value = google_service_account.sa_hop_a.email
}

output "sa_target_b_email" {
  value = google_service_account.sa_target_b.email
}

output "allowed_object_uri" {
  value = "gs://${google_storage_bucket.vault.name}/${local.allowed_prefix}report.txt"
}

output "denied_object_uri" {
  value = "gs://${google_storage_bucket.vault.name}/${local.denied_prefix}secrets.txt"
}

output "jit_expiry_iso" {
  value = local.jit_expiry_iso
}

output "env_tag_key" {
  value = "${var.project_id}/${google_tags_tag_key.env.short_name}"
}

