#!/usr/bin/env bash
set -euo pipefail

# Load shared lab environment & helpers
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../config/lab.env
source "${SCRIPT_DIR}/../config/lab.env"
# shellcheck source=../tests/assert_helpers.sh
source "${SCRIPT_DIR}/../tests/assert_helpers.sh"

PROJECT_ID="${PROJECT_ID:?PROJECT_ID must be set in config/lab.env}"
REGION="${REGION:-us-central1}"
PASS_COUNT=0
FAIL_COUNT=0

log_step() { echo -e "\n[LAB12] === $1 ==="; }

pass() { echo "  [PASS] $1"; ((PASS_COUNT++)); }
fail() { echo "  [FAIL] $1"; ((FAIL_COUNT++)); }

# 1. Verify required compliance APIs are enabled
log_step "1. Checking Compliance APIs"
for api in accessapproval.googleapis.com orgpolicy.googleapis.com essentialcontacts.googleapis.com logging.googleapis.com; do
  if gcloud services list --project="${PROJECT_ID}" --enabled --format="value(config.name)" | grep -qx "${api}"; then
    pass "API enabled: ${api}"
  else
    fail "API missing: ${api}"
  fi
done

# 2. Verify Resource Location Org Policy (Data Residency)
log_step "2. Checking Org Policy: constraints/gcp.resourceLocations"
if gcloud org-policies describe gcp.resourceLocations --project="${PROJECT_ID}" --format="json" 2>/dev/null | grep -q "australia-locations"; then
  pass "gcp.resourceLocations policy enforces Australia locations"
else
  fail "gcp.resourceLocations policy not found or missing expected allowlist"
fi

# 3. Verify Access Approval Settings (Preventive Support Gate)
log_step "3. Checking Access Approval Settings"
if gcloud access-approval settings get --project="${PROJECT_ID}" --format="value(enrolledServices)" 2>/dev/null | grep -q "BLOCK_ALL"; then
  pass "Access Approval enrolled with BLOCK_ALL"
else
  fail "Access Approval not enrolled or not set to BLOCK_ALL"
fi

# 4. Verify Essential Contacts (Security / Legal Alerts)
log_step "4. Checking Essential Contacts"
if gcloud essential-contacts list --project="${PROJECT_ID}" --format="value(notificationCategorySubscriptions)" 2>/dev/null | grep -q "SECURITY"; then
  pass "Essential Contact subscribed to SECURITY notifications"
else
  fail "No Essential Contact with SECURITY subscription found"
fi

# 5. Verify AXT & Access Approval Log Bucket and Sink
log_step "5. Checking AXT Compliance Log Bucket & Sink"
if gcloud logging buckets describe pcse-lab12-axt-compliance-logs --project="${PROJECT_ID}" --location="${REGION}" >/dev/null 2>&1; then
  pass "Regional log bucket pcse-lab12-axt-compliance-logs exists in ${REGION}"
else
  fail "Log bucket pcse-lab12-axt-compliance-logs missing in ${REGION}"
fi

if gcloud logging sinks describe pcse-lab12-axt-sink --project="${PROJECT_ID}" --format="value(filter)" 2>/dev/null | grep -q "accesstransparency.googleapis.com"; then
  pass "Log sink pcse-lab12-axt-sink filters Access Transparency events"
else
  fail "Log sink missing or filter does not match accesstransparency.googleapis.com"
fi

# 6. Optional: Negative Test (attempt dry-run/validation outside allowed region)
log_step "6. Summary"
echo "Passed: ${PASS_COUNT} | Failed: ${FAIL_COUNT}"
[[ "${FAIL_COUNT}" -eq 0 ]]
