# ------------------------------------------------------------------------------
# 1. ISOLATED VPC & RESTRICTED GOOGLE APIS ROUTING (199.36.153.4/30)
# PCSE Exam Trap: private.googleapis.com (.8/30) does NOT enforce VPC-SC on all
# services; restricted.googleapis.com (.4/30) is mandatory for strict VPC-SC.
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Enable Required APIs
# ------------------------------------------------------------------------------
locals {
    lab_apis = [
        "accesscontextmanager.googleapis.com",
        "storage.googleapis.com",
        "cloudasset.googleapis.com",
        "dns.googleapis.com"
    ]
}

resource "google_project_service" "apis" {
    for_each = toset(local.lab_apis)
    project = var.project_id
    service = each.value
    disable_on_destroy = false
}

resource "google_compute_network" "sc_vpc" {
    name = "vpc-sc-enforced"
    auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "sc_subnet" {
    name = "subnet-sc-private"
    ip_cidr_range = "10.30.0.0/24"
    region = var.region
    network = google_compute_network.sc_vpc.id
    private_ip_google_access = true
}

resource "google_compute_route" "restricted_googleapis" {
    name = "route-restricted-googleapis"
    dest_range = "199.36.153.4/30"

    network = google_compute_network.sc_vpc.name
    next_hop_gateway = "default-internet-gateway"
    priority = 100
}

resource "google_dns_managed_zone" "googleapis_private_zone" {
    name = "googleapis-restricted-zone"
    dns_name = "googleapis.com."
    description = "Force *.googleapis.com to restricted.googleapis.com VIPs"
    visibility = "private"

    private_visibility_config {
        networks {
            network_url = google_compute_network.sc_vpc.id
        }
    }
}

resource "google_dns_record_set" "googleapis_cname" {
    name = "*.googleapis.com."
    managed_zone = google_dns_managed_zone.googleapis_private_zone.name
    type = "CNAME"
    ttl = 300
    rrdatas = ["restricted.googleapis.com."]
}

resource "google_dns_record_set" "googleapis_a" {
    name = "restricted.googleapis.com."
    managed_zone = google_dns_managed_zone.googleapis_private_zone.name
    type = "A"
    ttl = 300
    rrdatas = ["199.36.153.4","199.36.153.5","199.36.153.6","199.36.153.7"]
}

# ------------------------------------------------------------------------------
# 2. WORKLOADS & PROTECTED DATA RESOURCES
# ------------------------------------------------------------------------------

resource "google_service_account" "perimeter_worker" {
    account_id = "sa-vpcsc-worker"
    display_name = "VPC-SC Internal Workload SA"
}

resource "google_storage_bucket" "sensitive_vault" {
    name = "${var.project_id}-vpcsc-vault"
    location = var.region
    uniform_bucket_level_access = true
    force_destroy = true
}

resource "google_project_iam_member" "worker_storage_admin" {
    project = var.project_id 
    role = "roles/storage.objectAdmin"
    member = "serviceAccount:${google_service_account.perimeter_worker.email}"
}

# ------------------------------------------------------------------------------
# 3. ACCESS CONTEXT MANAGER POLICY & ACCESS LEVEL
# ------------------------------------------------------------------------------

data "google_project" "current" {
  project_id = var.project_id
}

resource "google_access_context_manager_access_policy" "org_policy" {
    count = var.access_policy_id == "" ? 1 : 0
    parent = "organizations/${var.org_id}"
    title = "lab3-security-access-policy"
    depends_on = [google_project_service.apis]
}

locals {
    policy_id = var.access_policy_id != "" ? var.access_policy_id : google_access_context_manager_access_policy.org_policy[0].name
}

resource "google_access_context_manager_access_level" "corp_trusted_device" {
    parent = "accessPolicies/${local.policy_id}"
    name = "accessPolicies/${local.policy_id}/accessLevels/corp_trusted_device"
    title = "corp_trusted_device"

    basic {
        conditions {
            ip_subnetworks = [var.trusted_corp_cidr]

            # device_policy {
            #   require_screen_lock = true
            #   allowed_encryption_statuses = ["ENCRYPTED"]

            #   os_constraints {
            #       os_type = "DESKTOP_LINUX"
            #       minimum_version = "0.0.0"
            #   }
            # }
        }
    }
}

# ------------------------------------------------------------------------------
# 4. VPC SERVICE PERIMETER (ENFORCED + DRY-RUN + VPC ACCESSIBLE SERVICES + EGRESS)
# ------------------------------------------------------------------------------

resource "google_access_context_manager_service_perimeter" "prod_perimeter" {
    parent = "accessPolicies/${local.policy_id}"
    name = "accessPolicies/${local.policy_id}/servicePerimeters/lab3_prod_perimeter"
    title = "lab3_prod_perimeter"
    perimeter_type = "PERIMETER_TYPE_REGULAR"

    # ENFORCED CONFIGURATION (Blocks unauthorized calls immediately)
    status {
        resources = [
            "projects/${data.google_project.current.number}"
        ]

        restricted_services = [
            "storage.googleapis.com",
            "bigquery.googleapis.com"
        ]

        access_levels = [
            google_access_context_manager_access_level.corp_trusted_device.name
        ]

        # Defense-in-depth: Even inside the VPC, only allow Storage API calls,
        # blocking lateral exfiltration via BigQuery APIs from compromised VMs.

        vpc_accessible_services {
            enable_restriction = true
            allowed_services = ["storage.googleapis.com"]
        }

        # Granular Egress Policy (Replaces broad Perimeter Bridges on PCSE exam)
        dynamic "egress_policies" {
            for_each = var.external_project_number != "" ? [1] : []
            content {
                title = "allow-approved-sa-export-to-partner-project"
                egress_from {
                    identities = ["serviceAccount:${google_service_account.perimeter_worker.email}"]
                }
                egress_to {
                    resources = ["projects/${var.external_project_number}"]
                    operations {
                        service_name = "storage.googleapis.com"
                        method_selectors {
                            method = "google.storage.objects.create"
                        }
                    }
                }
            }
        }
    }

    # DRY-RUN CONFIGURATION (Audit-only testing before enforcing Secret Manager)
    use_explicit_dry_run_spec = true

    spec {
        resources = ["projects/${data.google_project.current.number}"]
        restricted_services = ["storage.googleapis.com", "bigquery.googleapis.com", "secretmanager.googleapis.com"]
        access_levels = [google_access_context_manager_access_level.corp_trusted_device.name]
    }
}

