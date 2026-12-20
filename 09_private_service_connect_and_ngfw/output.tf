output "vpc_name" {
  value = google_compute_network.psc_vpc.name
}

output "subnet_name" {
  value = google_compute_subnetwork.psc_subnetwork.name
}

output "psc_endpoint_ip" {
  value = google_compute_global_address.psc_apis_ip.address
}

output "psc_forwarding_rule" {
  value = google_compute_global_forwarding_rule.psc_apis_endpoint.name
}

output "ngfw_policy_name" {
  value = google_compute_network_firewall_policy.ngfw_policy.name
}

output "private_dns_zone" {
  value = google_dns_managed_zone.googleapis_private.name
}
