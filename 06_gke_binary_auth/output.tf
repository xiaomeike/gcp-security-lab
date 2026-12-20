output "cluster_name" {
    value = google_container_cluster.binauthz_cluster.name
}

output "cluster_location" {
    value = google_container_cluster.binauthz_cluster.location
}

output "policy_default_mode" {
    value = google_binary_authorization_policy.strict_policy.default_admission_rule[0].evaluation_mode
}