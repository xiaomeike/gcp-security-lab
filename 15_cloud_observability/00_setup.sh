#!/usr/bin/env bash
set -euo pipefail

# Load shared lab environment variables if present
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
[[ -f "${REPO_ROOT}/config/lab.env" ]] && source "${REPO_ROOT}/config/lab.env"

ZONE="${ZONE:-us-central1-a}"
DASHBOARD_NAME="Nginx Stack Monitoring"

# 1.5 Detect drift in OOTB default VPC/firewall rules; only invoke repair if needed
if [[ "${ENSURE_DEFAULT_VPC:-true}" == "true" ]]; then
  if ! gcloud compute networks describe default \
        --format="value(autoCreateSubnetworks,routingConfig.routingMode)" 2>/dev/null \
        | grep -qx $'True\tREGIONAL' \
     || ! gcloud compute firewall-rules describe default-allow-internal --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t10.128.0.0/9' \
     || ! gcloud compute firewall-rules describe default-allow-ssh      --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0' \
     || ! gcloud compute firewall-rules describe default-allow-rdp      --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0' \
     || ! gcloud compute firewall-rules describe default-allow-icmp     --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0'; then
    echo "[DEFAULT-VPC] Deviation detected; running repair..."
    "${REPO_ROOT}/scripts/ensure_default_vpc.sh"
  else
    echo "[DEFAULT-VPC] OOTB default VPC verified — skipping."
  fi
fi

echo "==> Creating nginxstack-1, nginxstack-2, and nginxstack-3 in ${ZONE}..."
for i in 1 2 3; do
  if gcloud compute instances describe "nginxstack-${i}" --zone="${ZONE}" &>/dev/null; then
    echo "    nginxstack-${i} already exists, skipping."
  else
    gcloud compute instances create "nginxstack-${i}" \
      --zone="${ZONE}" \
      --machine-type=e2-medium \
      --image-family=debian-12 \
      --image-project=debian-cloud \
      --tags=http-server \
      --metadata=startup-script='#!/bin/bash
        apt-get update
        apt-get install -y nginx
        systemctl enable --now nginx'
  fi
done

echo "==> Verifying instances..."
gcloud compute instances list --filter="name~'^nginxstack-[123]$'"

echo "==> Creating custom Cloud Monitoring dashboard: ${DASHBOARD_NAME}..."
gcloud monitoring dashboards create --config-from-file=- << EOF
{
  "displayName": "${DASHBOARD_NAME}",
  "mosaicLayout": {
    "columns": 12,
    "tiles": [
      {
        "xPos": 0,
        "yPos": 0,
        "width": 6,
        "height": 4,
        "widget": {
          "title": "CPU Utilization (nginxstack VMs)",
          "xyChart": {
            "dataSets": [
              {
                "timeSeriesQuery": {
                  "timeSeriesFilter": {
                    "filter": "metric.type=\"compute.googleapis.com/instance/cpu/utilization\" resource.type=\"gce_instance\" metadata.system_labels.\"name\"=monitoring.regex.full_match(\"nginxstack-.*\")",
                    "aggregation": {
                      "perSeriesAligner": "ALIGN_MEAN",
                      "alignmentPeriod": "60s"
                    }
                  }
                },
                "plotType": "LINE"
              }
            ]
          }
        }
      },
      {
        "xPos": 6,
        "yPos": 0,
        "width": 6,
        "height": 4,
        "widget": {
          "title": "Network Received Bytes (nginxstack VMs)",
          "xyChart": {
            "dataSets": [
              {
                "timeSeriesQuery": {
                  "timeSeriesFilter": {
                    "filter": "metric.type=\"compute.googleapis.com/instance/network/received_bytes_count\" resource.type=\"gce_instance\" metadata.system_labels.\"name\"=monitoring.regex.full_match(\"nginxstack-.*\")",
                    "aggregation": {
                      "perSeriesAligner": "ALIGN_RATE",
                      "alignmentPeriod": "60s"
                    }
                  }
                },
                "plotType": "LINE"
              }
            ]
          }
        }
      }
    ]
  }
}
EOF

echo "==> Setup complete. Open Monitoring > Dashboards in the Cloud Console."
