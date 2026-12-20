# -----------------------------------------------------------------------------
# Lab 11: Security Command Center Posture, SHA Custom Modules & VM Hardening
# -----------------------------------------------------------------------------

# 1. Dedicated VPC & Subnet with Private Google Access (no external IPs needed)
resource "google_compute_network" "lab11_vpc" {
    name = "${local.lab_prefix}-vpc"
    auto_create_subnetworks = false
} 

resource "google_compute_subnetwork" "lab11_subnet" {
    name = "${local.lab_prefix}-subnet"
    ip_cidr_range = "10.11.0.0/24"
    region = var.region
    network = google_compute_network.lab11_vpc.id
    private_ip_google_access = true

    log_config {
        aggregation_interval = "INTERVAL_5_SEC"
        flow_sampling = 0.5
        metadata = "INCLUDE_ALL_METADATA"
    }
}

# IAP-only SSH rule for hardened VMs (no 0.0.0.0/0 ingress)
resource "google_compute_firewall" "allow_iap_ssh" {
    name = "${local.lab_prefix}-allow-iap-ssh"
    network = google_compute_network.lab11_vpc.id

    allow {
        protocol = "tcp"
        ports = ["22"]
    }

    source_ranges = ["35.235.240.0/20"]
    target_tags = ["iap-ssh-allowed"]
}

# 2. Least-Privilege Custom Service Account for Compliant VM
resource "google_service_account" "hardened_vm_sa" {
    account_id = "${local.lab_prefix}-vm-sa"
    display_name = "Lab11 Hardened VM Least Privilege SA"
}

resource "google_project_iam_member" "vm_log_writer" {
    project = var.project_id
    role = "roles/logging.logWriter"
    member = "serviceAccount:${google_service_account.hardened_vm_sa.email}"
}


resource "google_project_iam_member" "vm_metric_writer" {
    project = var.project_id
    role = "roles/monitoring.metricWriter"
    member = "serviceAccount:${google_service_account.hardened_vm_sa.email}"
}

# 3. COMPLIANT Hardened VM (Shielded, OS Login, Serial Port Disabled, Custom SA, No Public IP)
resource "google_compute_instance" "vm_hardened" {
    name = "${local.lab_prefix}-vm-hardened"
    machine_type = "e2-micro"

    zone = var.zone
    tags = ["iap-ssh-allowed", "hardened"]

    labels = {
        env = "pcse-lab"
        compiance = "compliant"
        patch-group = "pcse-hardened"
    }

    boot_disk {
        initialize_params {
            image = "debian-cloud/debian-12"
            size = 20
            type = "pd-balanced"
        }
    }

    network_interface {
        subnetwork = google_compute_subnetwork.lab11_subnet.id
        # Deliberately NO access_config{} -> no ephemeral external IP
    }

    # Shielded VM Controls (PCSE Exam favourite)
    shielded_instance_config {
        enable_secure_boot = true
        enable_vtpm = true
        enable_integrity_monitoring = true
    }

    # Instance-level metadata hardening
    metadata = {
        enable-oslogin = "TRUE"
        enable-oslogin-2fa = "TRUE"
        block-project-ssh-keys = "TRUE"
        serial-port-enable = "FALSE"
        enable-guest-attributes = "FALSE"
        enable-osconfig = "TRUE" # Required for VM Manager Patching
    }

    # Least-privilege custom SA with cloud-platform scope (governed strictly by IAM roles)
    service_account {
        email = google_service_account.hardened_vm_sa.email
        scopes = ["https://www.googleapis.com/auth/cloud-platform"]
    }

    deletion_protection = false
    allow_stopping_for_update = true
}

# 4. NON-COMPLIANT Drift VM (Triggers SCC / SHA Custom Module findings)
data "google_compute_default_service_account" "default" {}

resource "google_compute_instance" "vm_noncompliant" {
    name = "${local.lab_prefix}-vm-noncompliant"
    machine_type = "e2-micro"
    zone = var.zone
    tags = ["iap-ssh-allowed", "drift-target"]

    labels = {
        env = "pcse-lab"
        compiance = "non-compliant"
        patch-group = "pcse-hardened"
    }

    boot_disk {
        initialize_params {
            image = "debian-cloud/debian-12"
            size = 20
            type = "pd-balanced"
        }
    }

    network_interface {
        subnetwork = google_compute_subnetwork.lab11_subnet.id
        # Intentionally attaches a public IP (triggers PUBLIC_IP_ADDRESS / custom SHA rule)
        access_config {}
    }

    # Deliberately disabled Shielded VM posture for negative verification
    shielded_instance_config {
        enable_secure_boot = false
        enable_vtpm = false
        enable_integrity_monitoring = false
    }

    # Weak metadata (allows project-wide SSH keys & disables OS Login)
    metadata = {
        enable-oslogin = "FALSE"
        block-project-ssh-keys = "FALSE"
        serial-port-enable = "TRUE"
        enable-osconfig = "TRUE" # Required for VM Manager Patching
    }

    # Anti-pattern: Default Compute Engine SA with full cloud-platform scope
    service_account {
        email = data.google_compute_default_service_account.default.email
        scopes = ["https://www.googleapis.com/auth/cloud-platform"]
    }

    deletion_protection = false
    allow_stopping_for_update = true
}

# 5. VM Manager (OS Config) Patch Deployment Policy (Monthly Maintenance Window)
resource "google_os_config_patch_deployment" "monthly_hardening" {
    patch_deployment_id = "${local.lab_prefix}-monthly-patch"
    description         = "PCSE Lab 11 automated security patching for labeled VMs"

    instance_filter {
        group_labels {
            labels = {
                patch-group = "pcse-hardened"
            }
        }
    }

    patch_config {
        reboot_config = "DEFAULT"
        apt {
            type = "DIST"
        }
    }

    duration = "3600s"

    recurring_schedule {
        time_zone {
            id = "Australia/Sydney"
        }
        time_of_day {
            hours = 2
            minutes = 0
            seconds = 0
            nanos = 0
        }
        monthly {
            week_day_of_month {
                week_ordinal = 1
                day_of_week = "SUNDAY"
            }
        }
    }
}

# 6. Project-Level Security Health Analytics (SHA) Custom Module
# Detects any Compute Engine instance with a public IP OR default service account
resource "google_scc_management_project_security_health_analytics_custom_module" "no_public_ip_or_default_sa" {
    project = var.project_id
    location = "global"
    display_name   = "pcse_lab11_block_public_ip_or_default_sa"
    enablement_state = "ENABLED"

    custom_config {
        predicate {
            expression = <<EOF
            (has(resource.networkInterfaces) && resource.networkInterfaces.exists(ni, has(ni.accessConfigs) && ni.accessConfigs.exists(ac, has(ac.natIP) || ac.type == "ONE_TO_ONE_NAT"))) ||
            (has(resource.serviceAccounts) && resource.serviceAccounts.exists(sa, sa.email.endsWith("-compute@developer.gserviceaccount.com")))
            EOF
        }
     
        resource_selector {
            resource_types = ["compute.googleapis.com/Instance"]
        }

        severity = "HIGH"
        description    = "Flags VMs with external IPs or attached default Compute Engine service accounts."
        recommendation = "Remove accessConfigs, attach a least-privilege custom SA, and route egress via Cloud NAT / IAP."
    }

   

}

# 7. Log-Based Metric & Alert for Shielded VM Integrity Failures (Late-night tamper detection)
resource "google_logging_metric" "integrity_failure_metric" {
    name = "${local.lab_prefix}-shielded-integrity-fail"
    filter = <<EOF
    resource.type="gce_instance"
    jsonPayload.earlyBootReportEvent.policyEvaluationPassed="false" OR
    jsonPayload.lateBootReportEvent.policyEvaluationPassed="false"
    EOF

    metric_descriptor {
        metric_kind = "DELTA"
        value_type = "INT64"
        unit = "1"
    }
}