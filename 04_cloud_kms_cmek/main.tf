resource "random_id" "suffix" {
    byte_length = 4
}

# 1. Enable Cloud KMS API

resource "google_project_service" "kms_api" {
    project = var.project_id
    service = "cloudkms.googleapis.com"
    disable_on_destroy = false
}

# 2. Retrieve the default GCS Service Agent for this project

data "google_storage_project_service_account" "gcs_sa" {
    project = var.project_id
}

# 3. Create KMS Key Ring (Must match the bucket region for CMEK)

resource "google_kms_key_ring" "lab4_keyring" {
    name = "${var.keyring_name}-${random_id.suffix.hex}"
    location = var.region
    project = var.project_id

    depends_on = [google_project_service.kms_api]
}

# 4. Create CryptoKey with 30-day automatic rotation

resource "google_kms_crypto_key" "lab4_cmek" {
    name = var.key_name
    key_ring = google_kms_key_ring.lab4_keyring.id
    rotation_period = var.rotation_period
    destroy_scheduled_duration = "86400s" # 24 horus (minimum) instead of 30 days

    version_template {
        algorithm = "GOOGLE_SYMMETRIC_ENCRYPTION"
        protection_level = var.protection_level
    }

    lifecycle {
        prevent_destroy = false
    }
}

# 5. Grant GCS Service Agent permission to encrypt/decrypt using this key

resource "google_kms_crypto_key_iam_member" "gcs_cmek_binding" {
    crypto_key_id = google_kms_crypto_key.lab4_cmek.id
    role = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
    member = "serviceAccount:${data.google_storage_project_service_account.gcs_sa.email_address}"
}

# 6. Create a GCS Bucket enforcing CMEK by default

resource "google_storage_bucket" "cmek_bucket" {
    name = "lab4-cmek-vault-${var.project_id}-${random_id.suffix.hex}"
    location = var.region
    project = var.project_id
    uniform_bucket_level_access = true
    force_destroy = true

    encryption {
        default_kms_key_name = google_kms_crypto_key.lab4_cmek.id
    }

    depends_on = [google_kms_crypto_key_iam_member.gcs_cmek_binding]
}
