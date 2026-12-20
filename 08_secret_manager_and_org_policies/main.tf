resource "google_project_service" "secretmanager" {
    project = var.project_id
    service = "secretmanager.googleapis.com"
    disable_on_destroy = false
}

# 1. Terraform manages the secret container & IAM, NOT the secret payload

resource "google_secret_manager_secret" "db_password" {
    secret_id = "pcse-lab-db-password"
    labels = local.common_labels

    replication {
        user_managed {
            replicas {
                location = var.region
            }
        }
    }

    depends_on = [google_project_service.secretmanager]
}

# 2. Dedicated App Service Account granted ONLY secretAccessor (cannot edit/delete secrets)

resource "google_service_account" "app_sa" {
    account_id = "pcse-secret-reader-sa"
    display_name = "PCSE Secret Reader SA"
}

resource "google_secret_manager_secret_iam_member" "secret_accessor" {
    secret_id = google_secret_manager_secret.db_password.secret_id
    role = "roles/secretmanager.secretAccessor"
    member = "serviceAccount:${google_service_account.app_sa.email}"
}

# 3. Organization Policies (Project-level overrides—high-frequency PCSE exam controls)

resource "google_project_organization_policy" "disable_sa_key_creation" {
    project = var.project_id
    constraint = "constraints/iam.disableServiceAccountKeyCreation"

    boolean_policy {
        enforced = true
    }
}

resource "google_project_organization_policy" "enforce_ubla" {
    project = var.project_id
    constraint = "constraints/storage.uniformBucketLevelAccess"

    boolean_policy {
        enforced = true
    }
}