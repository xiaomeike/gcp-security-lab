variable "log_retention_days" {
    description = "Retention period in days for the SIEM log bucket and BigQuery dataset"
    type = number
    default = 30
}

variable "audited_services" {
    description = "Services to enable DATA_READ and DATA_WRITE audit logs for"
    type = list(string)
    default = [
        "iam.googleapis.com",
        "secretmanager.googleapis.com",
        "storage.googleapis.com"
    ]
}