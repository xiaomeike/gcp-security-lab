#!/usr/bin/env bash
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL_SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
REPO_ROOT="$(cd "$(dirname "${REAL_SCRIPT}")/.." && pwd)"

if [[ -f "${REPO_ROOT}/config/lab.env" ]]; then
  set -a
  source "${REPO_ROOT}/config/lab.env"
  set +a
fi

cd "${LAB_DIR}"

# 1. preremove hook (e.g., purge KMS key versions, empty buckets, disable deletion protection)
if [[ -x "${LAB_DIR}/pre_teardown.sh" ]]; then
  echo "[PRE-TEARDOWN] Running pre_teardown.sh in $(basename "${LAB_DIR}")"
  "${LAB_DIR}/pre_teardown.sh"
fi

# 2. Core declarative destroy
echo "[TEARDOWN] Destroying Terraform in $(basename "${LAB_DIR}")"
terraform init -input=false >/dev/null
terraform destroy -auto-approve -input=false

# 3. postremove hook (e.g., clean up /tmp keys or local gcloud config overrides)
if [[ -x "${LAB_DIR}/post_teardown.sh" ]]; then
  echo "[POST-TEARDOWN] Running post_teardown.sh in $(basename "${LAB_DIR}")"
  "${LAB_DIR}/post_teardown.sh"
fi

rm -rf .terraform .terraform.lock.hcl terraform.tfstate terraform.tfstate.backup
echo "[DONE] Clean: $(basename "${LAB_DIR}")"