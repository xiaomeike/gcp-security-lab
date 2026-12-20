# ------------------------------------------------------------------------------
# Enable Required APIs
# ------------------------------------------------------------------------------
locals {
    lab_apis = [
        "assuredworkloads.googleapis.com",
        "accessapproval.googleapis.com",
        "orgpolicy.googleapis.com",
        "essentialcontacts.googleapis.com",
        "logging.googleapis.com",
        "cloudkms.googleapis.com"
    ]
}

resource "google_project_service" "apis" {
    for_each = toset(local.lab_apis)
    project = var.project_id
    service = each.value
    disable_on_destroy = false
}

# ------------------------------------------------------------------------------
# 1. Assured Workloads Boundary (Org-level Sovereign Folder)
#    PCSE: Bundles Resource Location + Personnel Access + CMEK + AXT defaults
# ------------------------------------------------------------------------------
resource "google_assured_workloads_workload" "sovereign_enclave" {
    count = var.enable_assured_workload ? 1 : 0
    compliance_regime = var.compliance_regime
    display_name = "${local.lab_prefix}-sovereign_enclave"
    location = var.region
    organization = var.org_id
    billing_account = "billingAccounts/${var.billing_account_id}"

    # Enforce key rotation & strict sovereign boundary
    kms_settings {
        next_rotation_time = timeadd(timestamp(), "24h")
        rotation_period = "2592000s" # 30 days
    }

    # Optional: block sovereign boundary violiation by default
    enable_sovereign_controls = true

    labels = {
        env = "lab12"
        compliance = "pcse-sec5"
    }

    lifecycle {
        ignore_changes = [kms_settings[0].next_rotation_time]
    }

    depends_on = [google_project_service.apis]
}

# ------------------------------------------------------------------------------
# 2. Data Residency Guardrail (Org Policy v2: constraints/gcp.resourceLocations)
#    PCSE: Prevents spinning up compute/storage outside approved jurisdictions
# ------------------------------------------------------------------------------
resource "google_org_policy_policy" "enforce_resource_location" {
    count = var.enable_org_policy_location ? 1 : 0
    # Christine's
    name = "projects/${var.project_id}/policies/gcp.resourceLocations"
    parent = "projects/${var.project_id}"
 
    spec {
        rules {
            values {
                allowed_values = var.resource_location_allowlist
            }
        }
    }

    depends_on = [google_project_service.apis]
}

# ------------------------------------------------------------------------------
# 3. Access Approval (Project-level Preventive Gate for Google Support)
#    PCSE: Cloud Audit Logs/AXT = Detective; Access Approval = Preventive
# ------------------------------------------------------------------------------
resource "google_project_access_approval_settings" "lab12_approval" {
    count = var.enable_access_approval? 1 : 0
    project_id = var.project_id
    notification_emails = [var.security_contact_email]

    enrolled_services {
        cloud_product = "all"
        enrollment_level = "BLOCK_ALL"
    }

    depends_on = [google_project_service.apis]
}

# ------------------------------------------------------------------------------
# 4. Essential Contacts (Routes Security & Legal Alerts / AXT Escalations)
# ------------------------------------------------------------------------------
resource "google_essential_contacts_contact" "security_contact" {
    parent = "projects/${var.project_id}"
    email = var.security_contact_email
    language_tag = "en-US"
    notification_category_subscriptions = ["SECURITY", "LEGAL" , "TECHNICAL"]

    depends_on = [google_project_service.apis]
}

# ------------------------------------------------------------------------------
# 5. Dedicated Log Bucket + Sink for Access Transparency & Approval Events
# ------------------------------------------------------------------------------
resource "google_logging_project_bucket_config" "axt_bucket" {
    project = var.project_id
    location = var.region
    bucket_id = "${local.lab_prefix}-axt-compliance-logs"
    retention_days = 365
    locked = false # Keep false for clean teardown in lab!

    depends_on = [google_project_service.apis]
}

resource "google_logging_project_sink" "axt_sink" {
    name = "${local.lab_prefix}-axt-sink"
    project = var.project_id
    destination = "logging.googleapis.com/projects/${var.project_id}/locations/${var.region}/buckets/${google_logging_project_bucket_config.axt_bucket.bucket_id}"

    # Captures both Access Transparency (provider access) & Access Approval decisions
    filter = <<-EOT
    logName:"accesstransformation.googleapis.com" OR 
    protoPayload.serviceName="accessapproval.googleapis.com"
    EOT

    unique_writer_identity = true
}