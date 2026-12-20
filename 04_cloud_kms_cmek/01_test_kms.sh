#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../tests/assert_helpers.sh"

cd "${SCRIPT_DIR}"

BUCKET_NAME=$(terraform output -raw bucket_name)
KEY_ID=$(terraform output -raw crypto_key_id)
TEST_FILE="/tmp/cmek_secret_test.txt"

echo "Sensitive PCSE Lab Data - $(date)" > "${TEST_FILE}"

echo "[*] 1. Uploading object to CMEK-enforced bucket: gs://${BUCKET_NAME}/"
gcloud storage cp "${TEST_FILE}" "gs://${BUCKET_NAME}/secret.txt" --quiet

echo "[*] 2. Verifying object metadata confirms CMEK encryption..."
APPLIED_KEY=$(gcloud storage objects describe "gs://${BUCKET_NAME}/secret.txt" --format="value(kmsKey)")

if [[ "${APPLIED_KEY}" == *"${KEY_ID}"* ]]; then
  echo "[PASS] Object is encrypted with expected CMEK: ${APPLIED_KEY}"
else
  echo "[FAIL] Expected key ${KEY_ID}, but got: ${APPLIED_KEY}"
  exit 1
fi

echo "[*] 3. Testing key version disablement (crypto-shredding / access revocation)..."
PRIMARY_VERSION=$(gcloud kms keys versions list \
  --key="$(basename "${KEY_ID}")" \
  --keyring="$(basename "$(dirname "$(dirname "${KEY_ID}")")")" \
  --location="${REGION}" \
  --filter="state=ENABLED" \
  --format="value(name)" | head -n 1)

gcloud kms keys versions disable "${PRIMARY_VERSION}" \
  --key="$(basename "${KEY_ID}")" \
  --keyring="$(basename "$(dirname "$(dirname "${KEY_ID}")")")" \
  --location="${REGION}" --quiet

echo "[*] 4. Confirming read access fails while key version is DISABLED..."
if gcloud storage cp "gs://${BUCKET_NAME}/secret.txt" /tmp/cmek_downloaded.txt 2>/dev/null; then
  echo "[FAIL] Object should not be readable when KMS key version is disabled!"
  exit 1
else
  echo "[PASS] Access denied as expected when KMS key version is disabled."
fi

echo "[*] 5. Re-enabling key version and cleaning up temp files..."
gcloud kms keys versions enable "${PRIMARY_VERSION}" \
  --key="$(basename "${KEY_ID}")" \
  --keyring="$(basename "$(dirname "$(dirname "${KEY_ID}")")")" \
  --location="${REGION}" --quiet

rm -f "${TEST_FILE}" /tmp/cmek_downloaded.txt
echo "[+] All Cloud KMS CMEK tests passed!"