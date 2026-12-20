# ------------------------------------------------------------------------------
# Enable Required APIs
# ------------------------------------------------------------------------------
locals {
    lab_apis = [
        "compute.googleapis.com",
        "iap.googleapis.com",
        "oslogin.googleapis.com"
    ]
}

resource "google_project_service" "apis" {
    for_each = toset(local.lab_apis)
    project = var.project_id
    service = each.value
    disable_on_destroy = false
}

resource "google_project_organization_policy" "deny_external_ips" {
    project = var.project_id
    constraint = "compute.vmExternalIpAccess"

    list_policy {
        deny {
            all = true
        }
    }
}

resource "google_compute_network" "zero_trust_vpc" {
    name = "lab2-zero-trust-vpc"
    auto_create_subnetworks = false
    depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "private_subnet" {
    name = "lab2-private-subnet"
    ip_cidr_range = "10.20.0.0/24"
    region = var.region
    network = google_compute_network.zero_trust_vpc.id
    private_ip_google_access = true
}

resource "google_compute_router" "iap_router" {
    name = "lab2-iap-router"
    region = var.region
    network = google_compute_network.zero_trust_vpc.id
}

resource "google_compute_router_nat" "iap_nat" {
    name = "lab2-iap-nat"
    router = google_compute_router.iap_router.name
    region = var.region
    nat_ip_allocate_option = "AUTO_ONLY"
    source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

resource "google_compute_firewall" "allow_iap_ingress" {
    name = "lab2-allow-iap-ingress"
    network = google_compute_network.zero_trust_vpc.name

    allow {
        protocol = "tcp"
        ports = ["22", "80"]
    }

    # 35.235.240.0/20 = IAP TCP forwarding range
    # 130.211.0.0/22 & 35.191.0.0/16 = Google Cloud Load Balancer & Health Check ranges  
    # 199.36.153.8.30 & 199.36.153.4/30 = Private Google Access & Restricted Google Access  
    source_ranges = ["35.235.240.0/20", "130.211.0.0/22", "35.191.0.0/16"]
    target_tags = ["iap-protected"]
}

resource "google_compute_firewall" "deny_all_other_ingress" {
    name = "lab2-deny-all-other-ingress"
    network = google_compute_network.zero_trust_vpc.name
    priority = 65534

    deny {
        protocol = "all"
    }

    source_ranges = ["0.0.0.0/0"]
}

resource "google_service_account" "vm_sa" {
    account_id = "lab2-private-vm-sa"
    display_name = "Lab 2 Private VM Service Account"
    depends_on = [google_project_service.apis]
}

resource "google_compute_instance" "private_vm" {
    name = "lab2-private-bastion"
    machine_type = "e2-micro"
    zone = var.zone
    tags = ["iap-protected"]

    metadata = {
        enable-oslogin = "TRUE"
        startup-script = <<-EOF
          #!/bin/bash
          apt-get update && apt-get install -y nginx
          echo "<h1>PCSE Zero Trust IAP Protected App</h1><p>Hostname: $(hostname)</p>" > /var/www/html/index.html
          systemctl enable --now nginx
        EOF
    }

    boot_disk {
        initialize_params {
            image = "debian-cloud/debian-12"
        }
    }

    network_interface {
        subnetwork = google_compute_subnetwork.private_subnet.id
    }

    service_account {
        email = google_service_account.vm_sa.email
        scopes = ["cloud-platform"]
    }

    depends_on = [google_project_service.apis]
}

resource "google_compute_instance_group" "iap_ig" {
    name = "lab2-iap-ig"
    zone = var.zone
    instances = [google_compute_instance.private_vm.id]

    named_port {
        name = "tcp"
        port = 80
    }
}

resource "google_compute_health_check" "http_hc" {
    name = "lab2-iap-http-hc"
    http_health_check {
        port = 80
    }
}

resource "google_compute_backend_service" "iap_backend" {
    name = "lab2-iap-backend"
    protocol = "HTTP"
    port_name = "http"
    load_balancing_scheme = "EXTERNAL_MANAGED"
    health_checks = [google_compute_health_check.http_hc.id]

    backend {
        group = google_compute_instance_group.iap_ig.id
    }

    iap {
        enabled = true
    }
}

resource "google_compute_url_map" "iap_url_map" {
    name = "lab2-iap-url-map"
    default_service = google_compute_backend_service.iap_backend.id
}

resource "google_compute_global_address" "iap_lb_ip" {
    name = "lab2-iap-lb-ip"
}

resource "google_compute_target_http_proxy" "iap_http_proxy" {
    name = "lab2-iap-http-proxy"
    url_map = google_compute_url_map.iap_url_map.id
}

resource "google_compute_global_forwarding_rule" "iap_forwarding_rule" {
    name = "lab2-iap-forwarding-rule"
    target = google_compute_target_http_proxy.iap_http_proxy.id
    port_range = "80"
    ip_address = google_compute_global_address.iap_lb_ip.id
    load_balancing_scheme = "EXTERNAL_MANAGED"
}

resource "google_compute_instance_iam_member" "os_admin_login" {
    project = var.project_id
    zone = var.zone
    instance_name = google_compute_instance.private_vm.name
    role = "roles/compute.osAdminLogin"
    member = "user:${var.admin_email}"
}

data "google_access_context_manager_access_policy" "org_policy" {
    parent = "organizations/${var.org_id}"
}

locals {
    access_policy_id = data.google_access_context_manager_access_policy.org_policy.name
}

resource "google_access_context_manager_access_level" "iap_trusted_ip" {
    parent = "accessPolicies/${var.access_policy_id}"
    name = "accessPolicies/${var.access_policy_id}/accessLevels/iap_trusted_ip"
    title = "Lab2 Trusted Workstation IP"

    basic {
        conditions {
            ip_subnetworks = [var.trusted_corp_cidr]    
        }
    }
}

resource "google_iap_tunnel_instance_iam_member" "iap_accessor" {
    project = var.project_id
    zone = var.zone
    instance = google_compute_instance.private_vm.name
    role = "roles/iap.tunnelResourceAccessor"
    member = "user:${var.admin_email}"

    condition {
        title = "Require_Approved_Context"
        description = "Only allow IAP SSH tunneling when Access Level condition is met"
        expression  = "\"${google_access_context_manager_access_level.iap_trusted_ip.name}\" in request.auth.access_levels"
    }
}
