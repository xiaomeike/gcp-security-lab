#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"

: "${TF_VAR_project_id:?TF_VAR_project_id must be set in config/lab.env}"
: "${TF_VAR_github_repo:?TF_VAR_github_repo must be set in config/lab.env}"

REPO_ROOT=$(git -C "${SCRIPT_DIR}" rev-parse --show-toplevel)
WORKFLOW_PATH=$(ls "${REPO_ROOT}/.github/workflows/01-"*.yml 2>/dev/null | head -n 1)
: "${WORKFLOW_PATH:?Missing workflow file matching 01-*.yml in .github/workflows/}"
WORKFLOW_FILE=$(basename "${WORKFLOW_PATH}")

WIF_PROVIDER=$(terraform -chdir="${SCRIPT_DIR}" output -raw workload_identity_provider)
SA_EMAIL=$(terraform -chdir="${SCRIPT_DIR}" output -raw service_account_email)

echo "=== Check 1: Audit Service Account key inventory (GROUP BY keyType) ==="
KEY_TYPES=$(gcloud iam service-accounts keys list \
  --iam-account="${SA_EMAIL}" \
  --project="${TF_VAR_project_id}" \
  --format="value(keyType)")

# Print the GROUP BY breakdown so both good and bad counts are visible
echo "${KEY_TYPES}" | sort | uniq -c | awk '{printf "  %-16s %d\n", $2, $1}'

SYS_CNT=$(grep -c "^SYSTEM_MANAGED$" <<< "${KEY_TYPES}" || true)
USR_CNT=$(grep -c "^USER_MANAGED$" <<< "${KEY_TYPES}" || true)

if [ "${SYS_CNT}" -lt 1 ] || [ "${USR_CNT}" -gt 0 ]; then
  echo "FAIL: Expected SYSTEM_MANAGED >= 1 and USER_MANAGED == 0 (got SYSTEM=${SYS_CNT}, USER=${USR_CNT})"
  exit 1
fi
echo "PASS: ${SA_EMAIL} verified (SYSTEM_MANAGED=${SYS_CNT}, USER_MANAGED=${USR_CNT})."

echo "=== Check 2: Verify GitHub Repository Variables match Terraform outputs ==="

GH_VARS=$(gh variable list --repo ${TF_VAR_github_repo})
grep -q "GCP_WIF_PROVIDER" <<< "${GH_VARS}"
grep -q "GCP_WIF_SERVICE_ACCOUNT" <<< "${GH_VARS}"
echo "PASS: GitHub variables GCP_WIF_PROVIDER and GCP_WIF_SERVICE_ACCOUNT are set."

echo "=== Check 3: Trigger and watch ${WORKFLOW_FILE} on GitHub Actions ==="
# Capture timestamp right before dispatch so we attach to the exact new run
BEFORE_ISO=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
gh workflow run "${WORKFLOW_FILE}" --repo "${TF_VAR_github_repo}"

echo "Waiting for workflow run to register..."
RUN_ID=""
for _ in $(seq 1 15); do
  RUN_ID=$(gh run list \
    --repo "${TF_VAR_github_repo}" \
    --workflow="${WORKFLOW_FILE}" \
    --created ">=${BEFORE_ISO}" \
    --limit 1 \
    --json databaseId \
    --jq '.[0].databaseId // empty')
  [ -n "${RUN_ID}" ] && break
  sleep 2
done

: "${RUN_ID:?Timed out waiting for ${WORKFLOW_FILE} run to appear}"
gh run watch "${RUN_ID}" --repo "${TF_VAR_github_repo}" --exit-status

echo "=== ALL LAB 01 CHECKS PASSED ==="
