#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../scripts/gcp_helpers.sh"

cd "${SCRIPT_DIR}"

echo "[*] Enabling Container and Binary Authorization APIs..."

gcloud services enable binaryauthorization.googleapis.com container.googleapis.com --project="${PROJECT_ID}"

echo "[*] Initializing and applying Terraform..."
terraform init -upgrade
terraform apply -auto-approve

echo "[*] Fetching GKE cluster credentials..."
CLUSTER_NAME=$(terraform output -raw cluster_name)
CLUSTER_LOC=$(terraform output -raw cluster_location)
gcloud container clusters get-credentials "${CLUSTER_NAME}" --region="${CLUSTER_LOC}" 

echo "[+] Lab 06 Binary Authorization cluster and policy ready."