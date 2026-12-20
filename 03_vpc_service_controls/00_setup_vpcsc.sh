#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../scripts/gcp_helpers.sh"

#gcloud auth application-default login \
#  --scopes="https://www.googleapis.com/auth/cloud-platform,https://www.googleapis.com/auth/userinfo.email,openid"

ACCESS_POLICY_ID="$(gcloud access-context-manager policies list --organization="${ORG_ID}" --format="value(name)" 2>/dev/null | head -n 1)"
if [[ -z "${ACCESS_POLICY_ID}" ]]; then
  gcloud access-context-manager policies create --organization="${ORG_ID}" --title="PCSE Org Access Policy"
  ACCESS_POLICY_ID="$(gcloud access-context-manager policies list --organization="${ORG_ID}" --format="value(name)" | head -n 1)"
fi
export TF_VAR_access_policy_id="${ACCESS_POLICY_ID}"

gcloud services enable accesscontextmanager.googleapis.com dns.googleapis.com cloudasset.googleapis.com

cd "${SCRIPT_DIR}"
terraform init -upgrade
terraform apply -auto-approve 

echo "=== Setup Complete. Run ./01_test_vcpsc.sh to verify zero-trust posture ==="