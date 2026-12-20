#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"

# 1. Extract all IDs once from main.tf (Single Source of Truth)
SA_ID=$(awk -F'"' '/^[[:space:]]*account_id[[:space:]]*=[[:space:]]*"/ {print $2; exit}' "${SCRIPT_DIR}/main.tf")
POOL_ID=$(awk -F'"' '/^[[:space:]]*workload_identity_pool_id[[:space:]]*=[[:space:]]*"/ {print $2; exit}' "${SCRIPT_DIR}/main.tf")
PROVIDER_ID=$(awk -F'"' '/^[[:space:]]*workload_identity_pool_provider_id[[:space:]]*=[[:space:]]*"/ {print $2; exit}' "${SCRIPT_DIR}/main.tf")

# Fail fast if any ID could not be parsed from main.tf
: "${SA_ID:?Failed to parse account_id from main.tf}"
: "${POOL_ID:?Failed to parse workload_identity_pool_id from main.tf}"
: "${PROVIDER_ID:?Failed to parse workload_identity_pool_provider_id from main.tf}"

SA_EMAIL="${SA_ID}@${TF_VAR_project_id}.iam.gserviceaccount.com"

echo "1. Enable IAM, IAM Credentials, and STS APIs..."
gcloud services enable \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com \
  cloudresourcemanager.googleapis.com \
  --project="${TF_VAR_project_id}"

echo "2. Initializing and applying Terraform in ${SCRIPT_DIR}..."
terraform -chdir="${SCRIPT_DIR}" init -input=false

STATE_LIST=$(terraform -chdir="${SCRIPT_DIR}" state list 2>/dev/null || true)

if ! grep -q "^google_service_account\.github_actions$" <<< "${STATE_LIST}"; then # Not in Terraform
  if gcloud iam service-accounts describe "${SA_EMAIL}" --project="${TF_VAR_project_id}" >/dev/null 2>&1; then # in GCP
     echo "Importing existing Service Account (${SA_EMAIL}) into Terraform state..."
     terraform -chdir="${SCRIPT_DIR}" import -input=false \
       google_service_account.github_actions \
       "projects/${TF_VAR_project_id}/serviceAccounts/${SA_EMAIL}"
  fi
fi

# B. Workload Identity Pool: undelete if DELETED (30-day retention), then verify state
# Wait up to 60s for IAM propagation rather than masking PERMISSION_DENIED as NOT_FOUND
# Capture stdout+stderr and exit code without triggering errexit prematurely
set +e
POOL_OUTPUT=$(gcloud iam workload-identity-pools describe "${POOL_ID}" \
  --location="global" \
  --project="${TF_VAR_project_id}" \
  --format="value(state)" 2>&1)
RC=$?
set -e

if [[ ${RC} -eq 0 ]]; then
  POOL_STATE="${POOL_OUTPUT}"
elif [[ "${POOL_OUTPUT}" == *"NOT_FOUND"* ]]; then
  POOL_STATE="NOT_FOUND"
else
  echo "FATAL: Failed to describe Workload Identity Pool (${POOL_ID}):" >&2
  echo "${POOL_OUTPUT}" >&2
  exit ${RC}
fi

if [ "${POOL_STATE}" = "DELETED" ]; then
  echo "Undeleting soft-deleted Workload Identity Pool (${POOL_ID})..."
  gcloud iam workload-identity-pools undelete "${POOL_ID}" \
    --location="global" \
    --project="${TF_VAR_project_id}"

  POOL_STATE=$(gcloud iam workload-identity-pools describe "${POOL_ID}" \
    --location="global" \
    --project="${TF_VAR_project_id}" \
    --format="value(state)")
  echo "Verified Workload Identity Pool state: ${POOL_STATE}"
fi

if [ "${POOL_STATE}" = "ACTIVE" ] && ! grep -q "^google_iam_workload_identity_pool\.github_pool$" <<< "${STATE_LIST}"; then
  echo "Importing existing Workload Identity Pool (${POOL_ID}) into Terraform state..."
  terraform -chdir="${SCRIPT_DIR}" import -input=false \
    google_iam_workload_identity_pool.github_pool \
    "projects/${TF_VAR_project_id}/locations/global/workloadIdentityPools/${POOL_ID}"
fi

# C. OIDC Provider: undelete if DELETED, then verify state
PROV_STATE=$(gcloud iam workload-identity-pools providers describe "${PROVIDER_ID}" \
  --workload-identity-pool="${POOL_ID}" \
  --location="global" \
  --project="${TF_VAR_project_id}" \
  --format="value(state)" 2>/dev/null || echo "NOT_FOUND")

if [ "${PROV_STATE}" = "DELETED" ]; then
  echo "Undeleting soft-deleted OIDC Provider (${PROVIDER_ID})..."
  gcloud iam workload-identity-pools providers undelete "${PROVIDER_ID}" \
    --workload-identity-pool="${POOL_ID}" \
    --location="global" \
    --project="${TF_VAR_project_id}"

  PROV_STATE=$(gcloud iam workload-identity-pools providers describe "${PROVIDER_ID}" \
    --workload-identity-pool="${POOL_ID}" \
    --location="global" \
    --project="${TF_VAR_project_id}" \
    --format="value(state)")
  echo "Verified OIDC Provider state: ${PROV_STATE}"
fi

if [ "${PROV_STATE}" = "ACTIVE" ] && ! grep -q "^google_iam_workload_identity_pool_provider\." <<< "${STATE_LIST}"; then
  PROV_TF_ADDR=$(grep -E '^resource "google_iam_workload_identity_pool_provider"' "${SCRIPT_DIR}/main.tf" | awk -F'"' '{print $2"."$4}')
  if [ -n "${PROV_TF_ADDR}" ]; then
    echo "Importing existing OIDC Provider (${PROVIDER_ID}) into ${PROV_TF_ADDR}..."
    terraform -chdir="${SCRIPT_DIR}" import -input=false \
      "${PROV_TF_ADDR}" \
      "projects/${TF_VAR_project_id}/locations/global/workloadIdentityPools/${POOL_ID}/providers/${PROVIDER_ID}"
  fi
fi