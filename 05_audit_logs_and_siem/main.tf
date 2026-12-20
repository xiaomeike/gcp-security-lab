resource "random_id" "suffix" {
    byte_length = 4
}

# 1. Enable Data Access Audit Logs
resource "google_project_iam_audit_config" "data_access_logs" {
    for_each = toset(var.audited_services)
    project = var.project_id
    service = each.value

    audit_log_config {
        log_type = "ADMIN_READ"
    }
    audit_log_config {
        log_type = "DATA_READ"
    }
    audit_log_config {
        log_type = "DATA_WRITE"
    }
}

# 2. SIEM Streaming Destination (Pub/Sub Topic + Subscription)

resource "google_pubsub_topic" "siem_topic" {
    name = "siem-audit-export-${random_id.suffix.hex}"
    project = var.project_id
}

resource "google_pubsub_subscription" "siem_pull_sub" {
    name = "siem-collector-sub-${random_id.suffix.hex}"
    topic = google_pubsub_topic.siem_topic.id
    project = var.project_id

    message_retention_duration = "86400s"
    ack_deadline_seconds = 20
}

# 3. SIEM Analytics Destination (BigQuery Dataset)

resource "google_bigquery_dataset" "siem_dataset" {
    dataset_id = "siem_audit_logs_${random_id.suffix.hex}"
    friendly_name = "SIEM Security Audit Logs"
    location = var.region
    project = var.project_id
    default_table_expiration_ms = var.log_retention_days * 86400000
    delete_contents_on_destroy = true
}

# 4. Aggregated / Project-Level Log Sinks

resource "google_logging_project_sink" "siem_pubsub_sink" {
    name = "siem-realtime-sink-${random_id.suffix.hex}"
    project = var.project_id
    destination = "pubsub.googleapis.com/${google_pubsub_topic.siem_topic.id}"

    # Filter for Admin Activity, Data Access, and Policy Denied events

    filter = <<-EOT
      logName:"cloudaudit.googleapis.com%2Factivity" OR
      logName:"cloudaudit.googleapis.com%2Fdata_access" OR
      logName:"cloudaudit.googleapis.com%2Fpolicy"
    EOT

    unique_writer_identity = true
}

resource "google_logging_project_sink" "siem_bq_sink" {
    name = "siem-analytics-sink-${random_id.suffix.hex}"
    project = var.project_id
    destination = "bigquery.googleapis.com/projects/${var.project_id}/datasets/${google_bigquery_dataset.siem_dataset.dataset_id}"

    # Filter for Admin Activity, Data Access, and Policy Denied events

    filter = <<-EOT
      logName:"cloudaudit.googleapis.com%2Factivity" OR
      logName:"cloudaudit.googleapis.com%2Fdata_access" OR
      logName:"cloudaudit.googleapis.com%2Fpolicy"
    EOT

    bigquery_options {
        use_partitioned_tables = true
    }

    unique_writer_identity = true
}

# 5. Grant Log Sink Writer Identities Permission to Destinations

resource "google_pubsub_topic_iam_member" "sink_pubsub_publisher" {
    project = var.project_id
    topic = google_pubsub_topic.siem_topic.name
    role = "roles/pubsub.publisher"
    member = google_logging_project_sink.siem_pubsub_sink.writer_identity
}

resource "google_bigquery_dataset_iam_member" "sink_bq_publisher" {
    project = var.project_id
    dataset_id = google_bigquery_dataset.siem_dataset.dataset_id
    role = "roles/bigquery.dataEditor"
    member = google_logging_project_sink.siem_bq_sink.writer_identity
}