#!/usr/bin/env bash
set -euo pipefail

# Source the function under test (adjust path as needed)
# source ../01_workload_identity_federation/00_setup_wif.sh
get_pool_state() {
  local pool_id="$1"
  local project_id="$2"
  local output rc

  set +e
  output=$(gcloud iam workload-identity-pools describe "${pool_id}" \
    --location="global" \
    --project="${project_id}" \
    --format="value(state)" 2>&1)
  rc=$?
  set -e

  if [[ ${rc} -eq 0 ]]; then
    echo "${output}"
    return 0
  elif [[ "${output}" == *"NOT_FOUND"* ]]; then
    echo "NOT_FOUND"
    return 0
  else
    echo "FATAL: Failed to describe Workload Identity Pool (${pool_id}): ${output}" >&2
    return "${rc}"
  fi
}

assert_eq() {
  local expected="$1" actual="$2" name="$3"
  if [[ "${expected}" == "${actual}" ]]; then
    echo "[PASS] ${name}"
  else
    echo "[FAIL] ${name}: expected '${expected}', got '${actual}'" >&2
    exit 1
  fi
}

# --- Case 1: ACTIVE pool ---
gcloud() { echo "ACTIVE"; return 0; }
RES=$(get_pool_state "test-pool" "test-proj")
assert_eq "ACTIVE" "${RES}" "Active pool returns ACTIVE"

# --- Case 2: Soft-deleted pool (30-day window) ---
gcloud() { echo "DELETED"; return 0; }
RES=$(get_pool_state "test-pool" "test-proj")
assert_eq "DELETED" "${RES}" "Deleted pool returns DELETED"

# --- Case 3: Genuine NOT_FOUND ---
gcloud() {
  echo "ERROR: (gcloud.iam.workload-identity-pools.describe) NOT_FOUND: Requested entity was not found." >&2
  return 1
}
RES=$(get_pool_state "test-pool" "test-proj")
assert_eq "NOT_FOUND" "${RES}" "404 NOT_FOUND returns NOT_FOUND"

# --- Case 4: Forced PERMISSION_DENIED (IAM propagation race) ---
gcloud() {
  echo "ERROR: (gcloud.iam.workload-identity-pools.describe) PERMISSION_DENIED: Permission 'iam.workloadIdentityPools.get' denied." >&2
  return 1
}
set +e
ERR_OUT=$(get_pool_state "test-pool" "test-proj" 2>&1)
ERR_RC=$?
set -e
assert_eq "1" "${ERR_RC}" "PERMISSION_DENIED exits non-zero (fail-fast)"
[[ "${ERR_OUT}" == *"FATAL:"* && "${ERR_OUT}" == *"PERMISSION_DENIED"* ]] || {
  echo "[FAIL] Expected FATAL + PERMISSION_DENIED in stderr, got: ${ERR_OUT}" >&2
  exit 1
}
echo "[PASS] PERMISSION_DENIED surfaces raw GCP error"

# --- Case 5: Forced UNAUTHENTICATED / expired token ---
gcloud() {
  echo "ERROR: (gcloud.iam.workload-identity-pools.describe) UNAUTHENTICATED: Request had invalid authentication credentials." >&2
  return 2
}
set +e
ERR_OUT=$(get_pool_state "test-pool" "test-proj" 2>&1)
ERR_RC=$?
set -e
assert_eq "2" "${ERR_RC}" "UNAUTHENTICATED preserves exit code 2"
echo "[PASS] UNAUTHENTICATED aborts cleanly"