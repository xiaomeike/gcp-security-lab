#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../scripts/gcp_helpers.sh"

cd "${SCRIPT_DIR}"

echo "[*] Enabling required APIs for Lab 05 (Logging, Pub/Sub, BigQuery)..."
gcloud services enable \
  logging.googleapis.com \
  pubsub.googleapis.com \
  bigquery.googleapis.com \
  secretmanager.googleapis.com \
  --project="${PROJECT_ID}"

echo "[*] Initializing and applying Terraform..."
terraform init -upgrade
terraform apply -auto-approve 

echo "[+] Lab 05 Audit Logs & SIEM infrastructure ready."