terraform {
    required_version = ">=1.5.0"
    required_providers {
        google = {
            source = "hashicorp/google"
            version = ">= 5.30.0"
        }
    }    
}

provider "google" {
    project = var.project_id
    region = var.region
    zone = var.zone
    user_project_override = true
    billing_project = var.project_id
}

# ------------------------------------------------------------------------------
# 1. Cloud DLP (Sensitive Data Protection) Templates
# ------------------------------------------------------------------------------
resource "google_project_service" "dlp_api" {
    project = var.project_id
    service = "dlp.googleapis.com"
    disable_on_destroy = false
}

resource "google_data_loss_prevention_inspect_template" "pcse_inspect" {
    parent = "projects/${var.project_id}/locations/global"
    display_name = "pcse-lab-pii-inspect"
    description = "Inspects text for PII (Credit Cards, Emails, Phone Numhers)"

    depends_on = [google_project_service.dlp_api]

    inspect_config {
        min_likelihood = "POSSIBLE"
        include_quote = true

        info_types {
            name = "CREDIT_CARD_NUMBER"
        }

        info_types {
            name = "EMAIL_ADDRESS"
        }

        info_types {
            name = "PHONE_NUMBER"
        }

    }
}

resource "google_data_loss_prevention_deidentify_template" "pcse_mask" {
    parent = "projects/${var.project_id}/locations/global"
    display_name = "pcse-lab-pii-mask"
    description = "Mask sensitive PII characters while perserving last 4 digits"

    depends_on = [google_project_service.dlp_api]

    deidentify_config {
        info_type_transformations {
            transformations {
                primitive_transformation {
                    character_mask_config {
                        masking_character = "*"
                        number_to_mask = 12
                    }
                }
            }
        }
    }
}

# ------------------------------------------------------------------------------
# 2. Cloud Armor Edge Security Policy (WAF + Rate Limiting)
# ------------------------------------------------------------------------------
resource "google_compute_security_policy" "pcse_armor_policy" {
    name = "pcse-armor-waf-policy"
    description = "PCSE Lab Cloud Armor policy: SQLi, XSS, and Rate Limiting"

    # Block SQL Injection
    rule {
        action = "deny(403)"
        priority = 1000
        match {
            expr {
                expression = "evaluatePreconfiguredWaf('sqli-v33-stable')"
            }
        }
        preconfigured_waf_config {
            exclusion {
                target_rule_set = "sqli-v33-stable"
                target_rule_ids = ["owasp-crs-v030301-id942100-sqli"]
                request_query_param {
                    operator = "EQUALS"
                    value = "last_name"
                }
            }
        }
        description = "Deny SQL injection attacks (allow last_name param)"
    }

    # Block Cross-Site Scripting (XSS)
    rule {
        action = "deny(403)"
        priority = 1100
        match {
            expr {
                expression = "evaluatePreconfiguredWaf('xss-v33-stable')"
            }
        }
        description = "Deny XSS attacks"
    }

    # Rate-limit abusive client (>10 req/min -> 429)
    rule {
        action = "rate_based_ban"
        priority = 2000
        match {
            versioned_expr = "SRC_IPS_V1"
            config {
                src_ip_ranges = ["0.0.0.0/0"]
            }
            
        }
        rate_limit_options {
            conform_action = "allow"
            exceed_action = "deny(429)"
            enforce_on_key = "IP"
            rate_limit_threshold {
                count = 10
                interval_sec = 60
            }
            ban_duration_sec = 120
        }

        description = "Rate limit to 10 requests per minute per source IP"
    }

    # Default allow rule (required)
    rule {
        action = "allow"
        priority = 2147483647
        match {
            versioned_expr = "SRC_IPS_V1"
            config {
                src_ip_ranges = ["*"]
            }
        }

        description = "Default allow rule"
    }
}

# ------------------------------------------------------------------------------
# 3. Minimal HTTP Load Balancer + e2-micro Backend (to test Cloud Armor live)
# ------------------------------------------------------------------------------
resource "google_compute_network" "lab_vpc" {
    name = "pcse-armor-vpc"
    auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "lab_subnetwork" {
    name = "pcse-armor-subnetwork"
    ip_cidr_range = "10.10.10.0/24"
    region = var.region
    network = google_compute_network.lab_vpc.id
}

resource "google_compute_firewall" "allow_lb_health_check" {
    name = "pcse-allow-gfe-hc"
    network = google_compute_network.lab_vpc.name

    allow {
        protocol = "tcp"
        ports = ["80"]
    }

    # Google Front End (GFE) & Health Check IP ranges (PCSE exam staple!)
    source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
    target_tags = ["pcse-web"]
}

resource "google_compute_instance" "web_backend" {
    name = "pcse-armor-web-1"
    machine_type = "e2-micro"
    zone = var.zone
    tags = ["pcse-web"]

    boot_disk {
        initialize_params {
            image = "debian-cloud/debian-12"
            size = 10
        }
    }

    network_interface {
        subnetwork = google_compute_subnetwork.lab_subnetwork.id
        access_config {} # Ephemeral IP for apt-get install nginx during startup
    }

    metadata_startup_script = <<-EOF
        #!/usr/bin/env bash
        apt-get update -y && apt-get install -y nginx
        echo "PCSE Cloud Armor Backend OK" > /var/www/html/index.html
        systemctl enable --now nginx
    EOF
}

resource "google_compute_instance_group" "web_ig" {
    name = "pcse-armor-ig"
    zone = var.zone
    instances = [google_compute_instance.web_backend.id]

    named_port {
        name = "http"
        port = 80
    }
}

resource "google_compute_health_check" "http_hc" {
    name = "pcse-armor-http-hc"
    http_health_check {
        port = 80
    }
}

resource "google_compute_backend_service" "web_backend_svc" {
    name = "pcse-armor-backend-svc"
    protocol = "HTTP"
    port_name = "http"
    load_balancing_scheme = "EXTERNAL_MANAGED"
    health_checks = [google_compute_health_check.http_hc.id]
    security_policy = google_compute_security_policy.pcse_armor_policy.id

    backend {
        group = google_compute_instance_group.web_ig.id
    }
}

resource "google_compute_url_map" "web_url_map" {
    name = "pcse-armor-url-map"
    default_service = google_compute_backend_service.web_backend_svc.id
}

resource "google_compute_target_http_proxy" "web_http_proxy" {
    name = "pcse-armor-http-proxy"
    url_map = google_compute_url_map.web_url_map.id
}

resource "google_compute_global_forwarding_rule" "web_forwarding_rule" {
    name = "pcse-armor-fw-rule"
    load_balancing_scheme = "EXTERNAL_MANAGED"
    port_range = "80"
    target = google_compute_target_http_proxy.web_http_proxy.id
}