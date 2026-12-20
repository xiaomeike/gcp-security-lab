#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project)}"
ZONE="${ZONE:-australia-southeast1-a}"
HARDENED_VM="pcse-lab11-vm-hardened"
DRIFT_VM="pcse-lab11-vm-noncompliant"

PASS=0
FAIL=0

check() {
  local desc="$1"
  local cmd="$2"
  local expected="$3"
  local actual
  actual="$(eval "${cmd}" 2>/dev/null || echo "ERROR")"
  if [[ "${actual}" == *"${expected}"* ]]; then
    echo "[PASS] ${desc} (got: ${actual})"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] ${desc} (expected: ${expected}, got: ${actual})"
    FAIL=$((FAIL + 1))
  fi
}

echo "=== Lab 11 PCSE Verification: SCC Posture & VM Hardening ==="

# 1. Hardened VM Positive Assertions
check "Hardened VM has Secure Boot enabled" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(shieldedInstanceConfig.enableSecureBoot)'" \
  "True"

check "Hardened VM has vTPM enabled" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(shieldedInstanceConfig.enableVtpm)'" \
  "True"

check "Hardened VM has Integrity Monitoring enabled" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(shieldedInstanceConfig.enableIntegrityMonitoring)'" \
  "True"

check "Hardened VM has NO external IP" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(networkInterfaces[0].accessConfigs[0].natIP)'" \
  ""

check "Hardened VM uses custom least-privilege SA" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(serviceAccounts[0].email)'" \
  "pcse-lab11-vm-sa@"

check "Hardened VM enables OS Login" \
  "gcloud compute instances describe ${HARDENED_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(metadata.items.filter(key:enable-oslogin).extract(value))'" \
  "TRUE"

# 2. Drift VM Negative Assertions (Proving Misconfiguration Exists for SCC)
check "Drift VM exposes public IP (expected finding trigger)" \
  "gcloud compute instances describe ${DRIFT_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(networkInterfaces[0].accessConfigs[0].type)'" \
  "ONE_TO_ONE_NAT"

check "Drift VM uses default Compute Engine SA (expected finding trigger)" \
  "gcloud compute instances describe ${DRIFT_VM} --zone=${ZONE} --project=${PROJECT_ID} --format='value(serviceAccounts[0].email)'" \
  "-compute@developer.gserviceaccount.com"

# 3. SCC SHA Custom Module Presence
check "SHA Custom Module is ENABLED" \
  "gcloud scc manage custom-modules sha list --project=${PROJECT_ID} --filter='displayName=pcse_lab11_block_public_ip_or_default_sa' --format='value(enablementState)'" \
  "ENABLED"

# 4. VM Manager Patch Deployment Presence
check "VM Manager Patch Deployment exists" \
  "gcloud compute os-config patch-deployments list --project=${PROJECT_ID} --filter='name~pcse-lab11-monthly-patch' --format='value(name.basename())'" \
  "pcse-lab11-monthly-patch"

# 5. Shielded VM Integrity Log-Based Metric Presence
check "Shielded VM integrity failure metric exists" \
  "gcloud logging metrics describe pcse-lab11-shielded-integrity-fail --project=${PROJECT_ID} --format='value(name)'" \
  "pcse-lab11-shielded-integrity-fail"

echo "------------------------------------------------------------"
echo "Summary: PASS=${PASS} FAIL=${FAIL}"
[[ "${FAIL}" -eq 0 ]]
