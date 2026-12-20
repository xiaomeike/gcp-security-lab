variable "cluster_name" {
    description = "Base GKE cluster name (sourced from TF_VAR_cluster_name in lab.env)"
    type = string
}

variable "soc_alert_email" {
    description = "SOC alert recipient email (sourced from TF_VAR_soc_alert_email in lab.env)"
    type = string
}