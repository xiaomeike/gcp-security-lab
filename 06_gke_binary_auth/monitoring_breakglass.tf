# 1. Log-Based Counter Metric for Binary Authorization Break-Glass Events
resource "google_logging_metric" "binauthz_breakglass_metric" {
  name        = "binauthz_breakglass_override_count"
  project     = var.project_id
  description = "Counts GKE Pod creations using the Binary Authorization break-glass annotation."

  # Matches Kubernetes Admin Activity audit logs for Pod creation with break-glass=true
  filter = <<-EOT
    protoPayload.serviceName="k8s.io"
    AND protoPayload.methodName="io.k8s.core.v1.pods.create"
    AND labels."imagepolicywebhook.image-policy.k8s.io/break-glass"="true"
  EOT

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
    unit        = "1"

    labels {
      key         = "cluster_name"
      value_type  = "STRING"
      description = "GKE cluster where the break-glass override occurred"
    }

    labels {
      key         = "principal_email"
      value_type  = "STRING"
      description = "Identity that invoked the break-glass deployment"
    }
  }

  label_extractors = {
    "cluster_name"    = "EXTRACT(resource.labels.cluster_name)"
    "principal_email" = "EXTRACT(protoPayload.authenticationInfo.principalEmail)"
  }
}

# 2. Notification Channel (SOC Email)
resource "google_monitoring_notification_channel" "soc_email" {
  display_name = "SOC Security Alerts"
  project      = var.project_id
  type         = "email"

  labels = {
    email_address = var.soc_alert_email
  }
}

# 3. Cloud Monitoring Alert Policy Triggered by the Log-Based Metric
resource "google_monitoring_alert_policy" "binauthz_breakglass_alert" {
  display_name = "CRITICAL: GKE Binary Authorization Break-Glass Used"
  project      = var.project_id
  combiner     = "OR"
  severity     = "CRITICAL"

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      ## Binary Authorization Break-Glass Override Detected
      A Pod was deployed to GKE using the `image-policy.k8s.io/break-glass: "true"` annotation, bypassing container image attestation checks.

      **Immediate Triage Steps:**
      1. Inspect the `cluster_name` and `principal_email` labels on this alert.
      2. Verify whether an approved P1 incident ticket corresponds to this deployment.
      3. Review Cloud Audit Logs (`protoPayload.methodName="io.k8s.core.v1.pods.create"`) to inspect the unattested image digest.
    EOT
  }

  conditions {
    display_name = "Break-glass override count > 0"

    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.binauthz_breakglass_metric.name}\" AND resource.type=\"k8s_cluster\""
      duration        = "0s"
      comparison      = "COMPARISON_GT"
      threshold_value = 0

      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
        group_by_fields      = ["metric.label.cluster_name", "metric.label.principal_email"]
      }

      trigger {
        count = 1
      }
    }
  }

  notification_channels = [
    google_monitoring_notification_channel.soc_email.name
  ]

  alert_strategy {
    auto_close = "86400s" # Auto-close incident after 24 hours if no new overrides occur
  }

  depends_on = [google_logging_metric.binauthz_breakglass_metric]
}