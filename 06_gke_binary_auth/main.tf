# 1A. Production GKE Cluster (inherits project-wide ALWAYS_DENY default rule)

resource "google_container_cluster" "binauthz_cluster" {
    name = var.cluster_name
    location = var.region
    project = var.project_id

    enable_autopilot = true
    deletion_protection = false

    binary_authorization {
        evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
    }
}

# 1B. Dev Sandbox GKE Cluster (also uses the project singleton policy)

resource "google_container_cluster" "dev_cluster" {
    name = "${var.cluster_name}-dev"
    location = var.region
    project = var.project_id

    enable_autopilot = true
    deletion_protection = false

    binary_authorization {
        evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
    }
}

# 2. Project-Level Binary Authorization Policy (Deny All by Default + System Allowlist)

resource "google_binary_authorization_policy" "strict_policy" {
    project = var.project_id

    # Automatically allows Google-managed GKE system images (kube-system)
    global_policy_evaluation_mode = "ENABLE"

    default_admission_rule {
        evaluation_mode = "ALWAYS_DENY"
        enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
    }   

    cluster_admission_rules {
        cluster = "${var.region}.${google_container_cluster.dev_cluster.name}"
        evaluation_mode = "ALWAYS_ALLOW"
        enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
    }

    depends_on = [google_container_cluster.binauthz_cluster,google_container_cluster.dev_cluster]
}