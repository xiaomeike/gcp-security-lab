#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project)}"
echo "[pre_setup] Enabling required APIs for Lab 11 in project: ${PROJECT_ID}"

gcloud services enable \
  compute.googleapis.com \
  osconfig.googleapis.com \
  securitycenter.googleapis.com \
  logging.googleapis.com \
  monitoring.googleapis.com \
  iap.googleapis.com \
  --project="${PROJECT_ID}"

echo "[pre_setup] Ensuring VM Manager (OS Config) metadata flag is enabled at project level (optional best practice)"
gcloud compute project-info add-metadata \
  --project="${PROJECT_ID}" \
  --metadata=enable-osconfig=TRUE >/dev/null || true

echo "[pre_setup] Complete."
