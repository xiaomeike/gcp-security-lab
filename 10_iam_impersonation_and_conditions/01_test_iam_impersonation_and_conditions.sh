#!/usr/bin/env bash
set -euo pipefail

# Read Terraform outputs cleanly
BUCKET="$(terraform output -raw bucket_name)"
SA_HOP_A="$(terraform output -raw sa_hop_a_email)"
SA_TARGET_B="$(terraform output -raw sa_target_b_email)"
ALLOWED_URI="$(terraform output -raw allowed_object_uri)"
DENIED_URI="$(terraform output -raw denied_object_uri)"
PROJECT_ID="$(terraform output -raw project_id 2>/dev/null || gcloud config get-value project)"

echo "==================================================================="
echo " PCSE Lab 10: IAM Impersonation Chaining, CEL Conditions & Deny v2 "
echo "==================================================================="
echo "Target Bucket : gs://${BUCKET}"
echo "Hop A SA      : ${SA_HOP_A}"
echo "Target B SA   : ${SA_TARGET_B}"
echo "-------------------------------------------------------------------"

# TEST 1: Impersonate Target B DIRECTLY as Operator (MUST FAIL)
echo -n "[TEST 1] Direct impersonation Operator -> Target B (expect FAIL)... "
if gcloud auth print-access-token \
     --impersonate-service-account="${SA_TARGET_B}" \
     --quiet >/dev/null 2>&1; then
  echo "FAILED (unexpectedly succeeded! Check project-level TokenCreator bindings.)"
  exit 1
else
  echo "PASSED (blocked as expected)"
fi

# TEST 2: Chained Impersonation Operator -> Hop A -> Target B (MUST SUCCEED)
# Note: --impersonate-service-account accepts a comma-separated delegation chain
echo -n "[TEST 2] Chained impersonation Operator -> Hop A -> Target B (expect PASS)... "
CHAIN_TOKEN="$(gcloud auth print-access-token \
  --impersonate-service-account="${SA_HOP_A},${SA_TARGET_B}" \
  --lifetime=300s \
  --quiet 2>/dev/null || true)"

if [[ -n "${CHAIN_TOKEN}" ]]; then
  echo "PASSED (short-lived 300s token minted)"
else
  echo "FAILED (could not mint chained token; wait ~60s for IAM propagation and retry)"
  exit 1
fi

# TEST 3: Read allowed-team/ object with chained token (MUST SUCCEED)
echo -n "[TEST 3] Read ${ALLOWED_URI} via chained token (expect PASS)... "
if gcloud storage cat "${ALLOWED_URI}" \
     --impersonate-service-account="${SA_HOP_A},${SA_TARGET_B}" \
     --billing-project="" \
     --quiet >/dev/null 2>&1; then
  echo "PASSED"
else
  echo "FAILED (expected CEL prefix condition to allow read)"
  exit 1
fi

# TEST 4: Read restricted-pii/ object with chained token (MUST FAIL)
echo -n "[TEST 4] Read ${DENIED_URI} via chained token (expect FAIL)... "
if gcloud storage cat "${DENIED_URI}" \
     --impersonate-service-account="${SA_HOP_A},${SA_TARGET_B}" \
     --billing-project="" \
     --quiet >/dev/null 2>&1; then
  echo "FAILED (CEL prefix condition did NOT block restricted-pii/!)"
  exit 1
else
  echo "PASSED (blocked by CEL resource.name condition)"
fi

# TEST 5: Delete object inside prod-tagged bucket as objectAdmin (MUST FAIL due to IAM Deny)
echo -n "[TEST 5] Delete ${ALLOWED_URI} (objectAdmin vs IAM Deny v2, expect FAIL)... "
if gcloud storage rm "${ALLOWED_URI}" \
     --impersonate-service-account="${SA_HOP_A},${SA_TARGET_B}" \
     --billing-project="" \
     --quiet >/dev/null 2>&1; then
  echo "FAILED (object was deleted! Verify IAM Deny policy propagated)"
  exit 1
else
  echo "PASSED (IAM Deny v2 explicitly overrode roles/storage.objectAdmin)"
fi

# TEST 6: Verify Cloud Audit Log records delegation chain
echo -n "[TEST 6] Checking Cloud Audit Logs for iamcredentials.googleapis.com... "
LOG_HIT="$(gcloud logging read \
  'protoPayload.serviceName="iamcredentials.googleapis.com" AND protoPayload.methodName="GenerateAccessToken"' \
  --project="${PROJECT_ID}" \
  --limit=1 \
  --format='value(protoPayload.authenticationInfo.principalEmail)' 2>/dev/null || true)"

if [[ -n "${LOG_HIT}" ]]; then
  echo "PASSED (logged principal: ${LOG_HIT})"
else
  echo "INFO (no log returned yet; Cloud Logging ingestion may take 1-2 minutes)"
fi

echo "-------------------------------------------------------------------"
echo "All PCSE Lab 10 checks completed."
