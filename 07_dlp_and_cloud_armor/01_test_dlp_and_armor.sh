#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"

LB_IP=$(terraform -chdir="${SCRIPT_DIR}" output -raw lb_ip_address)
INSPECT_TPL=$(terraform -chdir="${SCRIPT_DIR}" output -raw dlp_inspect_template)
DEID_TPL=$(terraform -chdir="${SCRIPT_DIR}" output -raw dlp_deidentify_template)

echo "=== 1. Testing Cloud DLP Inspect + Characgter Masking ==="
ACCESS_TOKEN=$(gcloud auth print-access-token)
curl -sS -X POST \
  -H "Authorization: Bearer ${ACCESS_TOKEN}" \
  -H "Content-Type: application/json" \
  -H "X-Goog-User-Project: ${TF_VAR_project_id}" \
  "https://dlp.googleapis.com/v2/projects/${TF_VAR_project_id}/locations/global/content:deidentify" \
  -d "{
    \"inspectTemplateName\": \"${INSPECT_TPL}\",
    \"deidentifyTemplateName\": \"${DEID_TPL}\",
    \"item\": {
      \"value\": \"Customer Jane Doe (Jane.doe@example.com) paid with dard 1234-5678-9012-3456.\"
    }
  }" | jq -r '.item.value'

  echo ""
  echo "=== 2. Testing Cloud Armor WAF Rules against http://${LB_IP} ==="
  echo "(Note: Global LB propagation can take 2-3 minutes after terraform apply)"

  echo -n "Normal request (expect 200): "
  curl -sS -i -G "http://${LB_IP}/" | head -n 1

  echo -n "Valid surname 'Or' (expect 200): "
  curl -sS -i -G "http://${LB_IP}/" --data-urlencode "last_name=Or" | head -n 1

  echo -n "SQLi probe on last_name (expect 403): "
  curl -sS -i -G "http://${LB_IP}/" --data-urlencode "last_name='Or' or 1=1" | head -n 1

  echo -n "XSS probe (expect 403): "
  curl -sS -i -G "http://${LB_IP}/" --data-urlencode "q=<script>alert(1)</script>" | head -n 1

  

