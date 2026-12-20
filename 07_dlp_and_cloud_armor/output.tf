output "lb_ip_address" {
    description = "External Global HTTP Load Balance IP protected by Cloud Armor"
    value = google_compute_global_forwarding_rule.web_forwarding_rule.ip_address
}

output "dlp_inspect_template" {
    description = "Full resource name of the Cloud DLP Inspect Template"
    value = google_data_loss_prevention_inspect_template.pcse_inspect.id
}

output "dlp_deidentify_template" {
    description = "Full resource name of the Cloud DLP De-identify Template"
    value = google_data_loss_prevention_deidentify_template.pcse_mask.id
}