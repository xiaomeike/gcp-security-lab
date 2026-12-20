output "siem_pubsub_topic" {
    value = google_pubsub_topic.siem_topic.name
}

output "siem_pubsub_subscription" {
    value = google_pubsub_subscription.siem_pull_sub.name
}

output "siem_bq_dataset" {
    value = google_bigquery_dataset.siem_dataset.dataset_id
}

output "bq_sink_name" {
    value = google_logging_project_sink.siem_bq_sink.name
}

output "siem_sink_writer_identity" {
    value = google_logging_project_sink.siem_pubsub_sink.writer_identity
}

output "siem_bq_writer_identity" {
    value = google_logging_project_sink.siem_bq_sink.writer_identity
}