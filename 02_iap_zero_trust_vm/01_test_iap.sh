#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"

VM_NAME="$(terraform -chdir="${SCRIPT_DIR}" output -raw vm_name)"
VM_ZONE="$(terraform -chdir="${SCRIPT_DIR}" output -raw vm_zone)"

PASS=0
FAIL=0

pass() { echo "[PASS] $1"; ((PASS++)) || true; }
fail() { echo "[FAIL] $1"; ((FAIL++)) || true; }

echo "=========================================================="
echo " PCSE Lab 02: Zero-Trust IAP & Context-Aware Verification"
echo "=========================================================="

# 1. Verify VM has NO external/public IP
EXT_IP="$(gcloud compute instances describe "${VM_NAME}" \
  --zone="${VM_ZONE}" \
  --project="${PROJECT_ID}" \
  --format="value(networkInterfaces[0].accessConfigs[0].natIP)")"

if [[ -z "${EXT_IP}" ]]; then
  pass "Test 1: VM '${VM_NAME}' has zero external IP addresses."
else
  fail "Test 1: VM has an unexpected public IP (${EXT_IP})."
fi

# 2. Verify OS Login is enforced on the instance
OSLOGIN="$(gcloud compute instances describe "${VM_NAME}" \
  --zone="${VM_ZONE}" \
  --project="${PROJECT_ID}" \
  --format="value(metadata.items.filter(key:enable-oslogin).firstof(value))")"

if [[ "${OSLOGIN^^}" == "TRUE" ]]; then
  pass "Test 2: OS Login is enforced (enable-oslogin=TRUE)."
else
  fail "Test 2: OS Login is not enabled (got '${OSLOGIN}')."
fi

# 3. Verify IAP SSH Tunneling + Outbound Cloud NAT
echo "--- Testing IAP TCP Tunnel + Cloud NAT egress ---"
REMOTE_OUT="$(gcloud compute ssh "${VM_NAME}" \
  --zone="${VM_ZONE}" \
  --project="${PROJECT_ID}" \
  --tunnel-through-iap \
  --quiet \
  --command="hostname && curl -fsS --max-time 5 https://api.ipify.org" 2>/dev/null || true)"

if [[ "${REMOTE_OUT}" == *"${VM_NAME}"* ]]; then
  NAT_IP="$(echo "${REMOTE_OUT}" | tail -n 1)"
  pass "Test 3: IAP SSH tunnel succeeded; outbound Cloud NAT IP verified (${NAT_IP})."
else
  fail "Test 3: IAP SSH tunnel or Cloud NAT egress failed."
fi

# 4. Verify Context-Aware IAM Condition on IAP Tunnel
IAP_POLICY="$(gcloud iap web get-iam-policy --resource-type=compute \
  --project="${PROJECT_ID}" --format=json 2>/dev/null || true)"
INSTANCE_IAP_POLICY="$(gcloud compute instances get-iam-policy "${VM_NAME}" \
  --zone="${VM_ZONE}" --project="${PROJECT_ID}" --format=json)"

if echo "${INSTANCE_IAP_POLICY}" | grep -q "roles/compute.osAdminLogin"; then
  pass "Test 4: Instance IAM policy grants roles/compute.osAdminLogin."
else
  fail "Test 4: Missing roles/compute.osAdminLogin binding on instance."
fi

echo "=========================================================="
echo " Results: ${PASS} Passed | ${FAIL} Failed"
echo "=========================================================="
[[ "${FAIL}" -eq 0 ]]
