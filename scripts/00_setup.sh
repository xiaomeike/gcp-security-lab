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

# Ensure shared prototype files are linked
[[ -e common.tf ]]      || ln -s ../scripts/common.tf common.tf
[[ -e 99_teardown.sh ]] || ln -s ../scripts/99_teardown.sh 99_teardown.sh

# 1. preinstall hook (e.g., enable prerequisite APIs, stage local temp certs/keys)
if [[ -x "${LAB_DIR}/pre_setup.sh" ]]; then
  echo "[PRE-SETUP] Running pre_setup.sh in $(basename "${LAB_DIR}")"
  "${LAB_DIR}/pre_setup.sh"
fi

# 2. Core declarative state apply (prototype -> main.tf)
echo "[SETUP] Applying Terraform in $(basename "${LAB_DIR}")"
terraform init -input=false >/dev/null
terraform apply -auto-approve -input=false

# 3. postinstall hook (e.g., out-of-band secret seeding, uploading GCS test objects)
if [[ -x "${LAB_DIR}/post_setup.sh" ]]; then
  echo "[POST-SETUP] Running post_setup.sh in $(basename "${LAB_DIR}")"
  "${LAB_DIR}/post_setup.sh"
fi