locals {
    bucket_name = "${var.project_id}-${local.lab_prefix}-vault"
    allowed_prefix = "allowed-team/"
    denied_prefix = "restricted-pii/"

    # Evaluated at apply time for a reprducible, self-expiring JIT window
    jit_expiry_iso = timeadd(timestamp(), "${var.condition_ttl_minutes}m")

    lab_apis = [
        "iam.googleapis.com",
        "iamcredentials.googleapis.com",
        "cloudresourcemanager.googleapis.com",
        "storage.googleapis.com",
        "logging.googleapis.com",
        "orgpolicy.googleapis.com"
    ]
}

# ---------------------------------------------------------------------------
# 1. Enable Required APIs
# ---------------------------------------------------------------------------
resource "google_project_service" "apis" {
    for_each = toset(local.lab_apis)
    project = var.project_id
    service = each.value
    disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# 2. Resource Manager Tags (Modern PCSE pattern vs. brittle name matching)
# ---------------------------------------------------------------------------
resource "google_tags_tag_key" "env" {
    parent = "projects/${var.project_id}"
    short_name = "${local.lab_prefix}-env"
    depends_on = [google_project_service.apis]
}

resource "google_tags_tag_value" "sandbox" {
    parent = google_tags_tag_key.env.id
    short_name = var.allowed_env_tag_value
}

resource "google_tags_tag_value" "prod" {
    parent = google_tags_tag_key.env.id
    short_name = "prod"
}

# ---------------------------------------------------------------------------
# 3. Protected Storage Bucket (Two prefixes: allowed vs. restricted)
# ---------------------------------------------------------------------------
resource "google_storage_bucket" "vault" {
    name = local.bucket_name
    project = var.project_id
    location = var.region
    uniform_bucket_level_access = true
    force_destroy = true
    public_access_prevention = "enforced"
    depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_object" "allowed_obj" {
    name = "${local.allowed_prefix}report.txt"
    bucket = google_storage_bucket.vault.name
    content = "OK: Accessible via conditional impersonated token."
}

resource "google_storage_bucket_object" "denied_obj" {
    name = "${local.denied_prefix}report.txt"
    bucket = google_storage_bucket.vault.name
    content = "DENIED: BLOCKED by CEL resource.name prefix condition."
}

# Attach tag 'prod' to vault bucket to demonstrate Deny Policy evaluation
resource "google_tags_location_tag_binding" "bucket_tag" {
    parent = "//storage.googleapis.com/projects/_/buckets/${google_storage_bucket.vault.name}"
    tag_value = google_tags_tag_value.prod.id
    location = var.region
}

# ---------------------------------------------------------------------------
# 4. Two-Hop Service Account Chain (Least-Privilege Impersonation)
#    Operator -> sa_hop_a (Delegator) -> sa_target_b (Data Accessor)
# ---------------------------------------------------------------------------
resource "google_service_account" "sa_hop_a" {
    account_id = "${local.lab_prefix}-hop-a"
    display_name = "PCSE Lab 10 - Hop A (CI/CD Orchestrator)"
    project = var.project_id
    depends_on = [google_project_service.apis]
}

resource "google_service_account" "sa_target_b" {
    account_id = "${local.lab_prefix}-target-b"
    display_name = "PCSE Lab 10 - Target B (Scoped Bucket Reader)"
    project = var.project_id
    depends_on = [google_project_service.apis]
}

# Grant Operator permission to impersonate ONLY Hop A (Resource-level, NOT project-level!)
resource "google_service_account_iam_member" "operator_impersonate_hop_a" {
    service_account_id = google_service_account.sa_hop_a.name
    role = "roles/iam.serviceAccountTokenCreator"
    member = local.operator_iam_member

    condition {
        title = "JIT_Operator_To_HopA"
        description = "Time-boxed impersonation window mimicking PAM/sudo ticket"
        expression = "request.time < timestamp('${local.jit_expiry_iso}')"
    }
}

# Grant Hop A permission to impersonate Target B (Chained Delegation)
resource "google_service_account_iam_member" "hop_a_impersonate_target_b" {
    service_account_id = google_service_account.sa_target_b.name
    role = "roles/iam.serviceAccountTokenCreator"
    member = "serviceAccount:${google_service_account.sa_hop_a.email}"
}

# Grant Target B conditional read access ONLY to allowed-team/ prefix
# Note: roles/storage.objectViewer is required; IAM Conditions evaluate object paths
resource "google_storage_bucket_iam_member" "target_b_conditional_read" {
    bucket = google_storage_bucket.vault.name
    role = "roles/storage.objectViewer"
    member = "serviceAccount:${google_service_account.sa_target_b.email}"

    condition {
        title = "Prefix_And_Time_Guardrail"
        description = "Allow reading only allowed-team/ objects before JIT expiry"
        expression = <<-EOT
          resource.name.startsWith("projects/_/buckets/${google_storage_bucket.vault.name}/objects/${local.allowed_prefix}") &&
          request.time < timestamp("${local.jit_expiry_iso}")
        EOT
    }
}

# Grant Target B delete permission deliberately so we can prove IAM Deny overrides Allow
resource "google_storage_bucket_iam_member" "target_b_allow_delete_for_deny_test" {
    bucket = google_storage_bucket.vault.name
    role = "roles/storage.objectAdmin"
    member = "serviceAccount:${google_service_account.sa_target_b.email}"
}

# ---------------------------------------------------------------------------
# 5. IAM Deny Policy (v2) - Hard Guardrail Overriding Allow
#    Blocks storage.objects.delete on buckets tagged prod, even for objectAdmin
# ---------------------------------------------------------------------------
resource "google_iam_deny_policy" "block_prod_bucket_delete" {
    count = var.enable_deny_policy ? 1 : 0
    parent = urlencode("cloudresourcemanager.googleapis.com/projects/${var.project_id}")
    name = "${local.lab_prefix}-deny-prod-delete"
    display_name = "PCSE Lab 10 - Deny Object Deletion on Prod-Tagged Buckets"

    rules {
        description = "Explicitly deny storage.objects.delete for Target B when resource is tagged prod"
        deny_rule {
            denied_principals = [
                "principal://iam.googleapis.com/projects/-/serviceAccounts/${google_service_account.sa_target_b.email}"
            ]

            denied_permissions = [
                "storage.googleapis.com/objects.delete"
            ]

            denial_condition {
                title = "Only_On_Prod_Tag"
                expression = "resource.matchTag('${var.project_id}/${google_tags_tag_key.env.short_name}', 'prod')"
            }
        }
    }

    depends_on = [google_tags_location_tag_binding.bucket_tag]
}

# ---------------------------------------------------------------------------
# 6. Data Access Audit Logs (Required to capture IAM Token Generation events)
# ---------------------------------------------------------------------------
resource "google_project_iam_audit_config" "iamcredientials_audit" {
    project = var.project_id
    service = "iam.googleapis.com"

    audit_log_config {
        log_type = "ADMIN_READ"
    }
    audit_log_config {
        log_type = "DATA_READ"
    }
    audit_log_config {
        log_type = "DATA_WRITE"
    }
}

