# ------------------------------------------------------------------------------
# Enable Required APIs
# ------------------------------------------------------------------------------
locals {
    lab_apis = [
        "iam.googleapis.com",
        "iamcredentials.googleapis.com",
        "sts.googleapis.com",
        "cloudresourcemanager.googleapis.com"
    ]
}

resource "google_project_service" "apis" {
    for_each = toset(local.lab_apis)
    project = var.project_id
    service = each.value
    disable_on_destroy = false
}

resource "google_service_account" "github_actions" {
    account_id = "github-actions-lab1"
    display_name = "GitHub Actions Keyless Lab SA"
    depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "viewer" {
    project = var.project_id
    role = "roles/viewer"
    member = "serviceAccount:${google_service_account.github_actions.email}"
}

resource "google_iam_workload_identity_pool" "github_pool" {
    workload_identity_pool_id = "github-pool-v1"
    display_name = "GitHub Actions Pool"
    depends_on = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
    workload_identity_pool_id = google_iam_workload_identity_pool.github_pool.workload_identity_pool_id
    workload_identity_pool_provider_id = "github-oidc"
    display_name = "GitHub OIDC Provider"

    attribute_mapping = {
        "google.subject" = "assertion.sub"
        "attribute.actor" = "assertion.actor"
        "attribute.repository" = "assertion.repository"
    }

    attribute_condition = "assertion.repository == '${var.github_repo}'"

    oidc {
        issuer_uri = "https://token.actions.githubusercontent.com"
    }
}

resource "google_service_account_iam_member" "wif_bind" {
  service_account_id = google_service_account.github_actions.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github_pool.name}/attribute.repository/${var.github_repo}"
}
