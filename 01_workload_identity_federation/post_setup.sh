#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

echo "4. Sync WIF outputS TO GitHub Repository Variables..."
WIF_PROVIDER=$(terraform -chdir="${SCRIPT_DIR}" output -raw workload_identity_provider)
SA_EMAIL=$(terraform -chdir="${SCRIPT_DIR}" output -raw service_account_email)

gh variable set GCP_WIF_PROVIDER --body "${WIF_PROVIDER}" --repo "${TF_VAR_github_repo}"
gh variable set GCP_WIF_SERVICE_ACCOUNT --body "${SA_EMAIL}" --repo "${TF_VAR_github_repo}"