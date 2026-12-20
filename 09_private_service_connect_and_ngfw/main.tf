# Enable required APIs (safe to keep if not already enabled in common.tf)
resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "dns" {
  service            = "dns.googleapis.com"
  disable_on_destroy = false
}

# 1. Custom VPC & Private Subnet
resource "google_compute_network" "psc_vpc" {
    name = "${local.lab_prefix}-vpc"
    auto_create_subnetworks = false
    routing_mode = "REGIONAL"

    depends_on = [google_project_service.compute]    
}

resource "google_compute_subnetwork" "psc_subnetwork" {
    name = "${local.lab_prefix}-subnet"
    ip_cidr_range = var.subnet_cidr
    region = var.region
    network = google_compute_network.psc_vpc.id
    private_ip_google_access = true
}

# 2. Private Service Connect (PSC) Endpoint for Google APIs
resource "google_compute_global_address" "psc_apis_ip" {
    name = "${local.lab_prefix}-apis-ip"
    purpose = "PRIVATE_SERVICE_CONNECT"
    address_type = "INTERNAL"
    network = google_compute_network.psc_vpc.id
    address = var.psc_internal_ip
}

resource "google_compute_global_forwarding_rule" "psc_apis_endpoint" {
    name = "pcsepscendpoint" # Must be 1-20 lowercase alphanumeric chars for all-apis
    target = "all-apis"
    network = google_compute_network.psc_vpc.id
    ip_address = google_compute_global_address.psc_apis_ip.id
    load_balancing_scheme = ""
}

# 3. NGFW: Global Network Firewall Policy
resource "google_compute_network_firewall_policy" "ngfw_policy" {
    name = "${local.lab_prefix}-ngfw-policy"
    description = "Lab 09 NGFW policy for PSC and zero-trust ingress/egress control"

    depends_on = [google_project_service.compute]
}

resource "google_compute_network_firewall_policy_association" "ngfw_assoc" {
    name = "${local.lab_prefix}-ngfw-assoc"
    attachment_target = google_compute_network.psc_vpc.id
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
}

# Rule 100: Allow IAP SSH ingress (with logging)
resource "google_compute_network_firewall_policy_rule" "allow_iap_ssh" {
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
    priority = 100
    direction = "INGRESS"
    action = "allow"
    enable_logging = true
    description     = "Allow SSH from Google IAP range only"

    match {
        src_ip_ranges = ["35.235.240.0/20"]
        layer4_configs {
            ip_protocol = "tcp"
            ports = ["22"]
        }
    }
}

# Rule 200: Allow internal VPC traffic
resource "google_compute_network_firewall_policy_rule" "allow_internal" {
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
    priority = 200
    direction = "INGRESS"
    action = "allow"
    enable_logging = false
    description = "Allow intra-subnet communication"

    match {
        src_ip_ranges = ["${var.subnet_cidr}"]
        layer4_configs {
            ip_protocol = "all"
        }
    }
}

# Rule 1000: Deny all other ingress (logged)
resource "google_compute_network_firewall_policy_rule" "deny_all_ingress" {
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
    priority = 1000
    direction = "INGRESS"
    action = "deny"
    enable_logging = true
    description = "Default explicit deny for all other ingress"

    match {
        src_ip_ranges = ["0.0.0.0/0"]
        layer4_configs {
            ip_protocol = "all"
        }
    }
}

# Rule 1100: Allow egress to PSC Google APIs endpoint
resource "google_compute_network_firewall_policy_rule" "allow_egress_psc" {
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
    priority = 1100
    direction = "EGRESS"
    action = "allow"
    enable_logging = false
    description = "Allow egress to PSC all-apis endpoint"

    match {
        dest_ip_ranges = ["${var.psc_internal_ip}/32"]
        layer4_configs {
            ip_protocol = "tcp"
            ports = ["443"]
        }
    }
}

# Rule 2000: Block egress to test malicious range (RFC 5737 TEST-NET-3)
resource "google_compute_network_firewall_policy_rule" "deny_all_egress" {
    firewall_policy = google_compute_network_firewall_policy.ngfw_policy.name
    priority = 2000
    direction = "EGRESS"
    action = "deny"
    enable_logging = true
    description = "Block egress to simulated blocked external range"

    match {
        dest_ip_ranges = ["203.0.113.0/24"]
        layer4_configs {
            ip_protocol = "all"
        }
    }
}

# 4. Private DNS Zone routing *.googleapis.com to the PSC Endpoint IP (Exam classic)
resource "google_dns_managed_zone" "googleapis_private" {
    name = "${local.lab_prefix}-googleapis-psc"
    dns_name = "googleapis.com."
    description = "Route Google APIs privately via PSC endpoint"
    visibility = "private"
    labels = local.common_labels

    private_visibility_config {
        networks {
            network_url = google_compute_network.psc_vpc.id
        }
    }

    depends_on = [google_project_service.dns]
}

# Wildcard A record pointing *.googleapis.com to the PSC endpoint IP
resource "google_dns_record_set" "googleapis_wildcard_a" {
    name = "*.googleapis.com."
    managed_zone = google_dns_managed_zone.googleapis_private.name
    type = "A"
    ttl = 300
    rrdatas = [google_compute_global_address.psc_apis_ip.address]
}

# Optional apex A record for bare googleapis.com
resource "google_dns_record_set" "googleapis_apex_a" {
    name = "googleapis.com."
    managed_zone = google_dns_managed_zone.googleapis_private.name
    type = "A"
    ttl = 300
    rrdatas = [google_compute_global_address.psc_apis_ip.address]
}