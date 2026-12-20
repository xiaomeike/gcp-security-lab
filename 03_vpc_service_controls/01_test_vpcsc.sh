#!/usr/bin/env bash
set -euo pipefail
source ../config/lab.env

BUCKET=$(terraform output -raw protected_bucket)
PERIMETER=$(terraform output -raw perimeter_name)

echo "=== 1. Positive Test: Access from Trusted Corporate IP (Access Level Match) ==="
echo "pcse-secret-payload" | gcloud storage cp - "${BUCKET}/classified.txt"
gcloud storage ls "${BUCKET}/classified.txt"

echo "=== 2. Negative Test: Simulate Untrusted IP / Cloud Shell Bypass ==="
echo "[INFO] To trigger a VPC_SERVICE_CONTROLS denial log:"
echo "       Run 'gcloud storage ls ${BUCKET}' from Google Cloud Shell (outside ${BUCKET}'s Access Level)."

echo "=== 3. Inspect VPC-SC Audit Logs & Dry-Run Violations ==="
gcloud logging read \
  'protoPayload.metadata.@type="type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata"' \
  --limit=5 \
  --format="table(timestamp, protoPayload.authenticationInfo.principalEmail, protoPayload.metadata.violationReason, protoPayload.metadata.securityPolicyInfo.servicePerimeterName)"