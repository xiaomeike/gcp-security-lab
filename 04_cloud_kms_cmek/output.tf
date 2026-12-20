output "keyring_name" {
    value = google_kms_key_ring.lab4_keyring.name
}

output "crypto_key_id" {
    value = google_kms_crypto_key.lab4_cmek.id
}

output "bucket_name" {
    value = google_storage_bucket.cmek_bucket.name
}

output "gcs_service_agent" {
    value = data.google_storage_project_service_account.gcs_sa.email_address
}
