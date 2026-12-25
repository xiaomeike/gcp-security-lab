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

# 1.5 Detect drift in OOTB default VPC/firewall rules; only invoke repair if needed
if [[ "${ENSURE_DEFAULT_VPC:-true}" == "true" ]]; then
  if ! gcloud compute networks describe default \
        --format="value(autoCreateSubnetworks,routingConfig.routingMode)" 2>/dev/null \
        | grep -qx $'True\tREGIONAL' \
     || ! gcloud compute firewall-rules describe default-allow-internal --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t10.128.0.0/9' \
     || ! gcloud compute firewall-rules describe default-allow-ssh      --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0' \
     || ! gcloud compute firewall-rules describe default-allow-rdp      --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0' \
     || ! gcloud compute firewall-rules describe default-allow-icmp     --format="value(priority,sourceRanges)" 2>/dev/null | grep -qx $'65534\t0.0.0.0/0'; then
    echo "[DEFAULT-VPC] Deviation detected; running repair..."
    "${REPO_ROOT}/scripts/ensure_default_vpc.sh"
  else
    echo "[DEFAULT-VPC] OOTB default VPC verified — skipping."
  fi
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
