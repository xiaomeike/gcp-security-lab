#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"

: "${TF_VAR_project_id:?TF_VAR_project_id must be set in lab.var}"
: "${TF_VAR_region:?TF_VAR_region must be set in lab.var}"
: "${TF_VAR_zone:?TF_VAR_zone must be set in lab.var}"

echo "1. Enabling Cloud DLP and Compute (Cloud Armor) APIs..."
gcloud services enable dlp.googleapis.com compute.googleapis.com --project=${TF_VAR_project_id}

echo "2. Initializing and applying Terraform in ${SCRIPT_DIR}..."
terraform -chdir="${SCRIPT_DIR}" init -input=false
terraform -chdir="${SCRIPT_DIR}" apply -auto-approve -input=false
