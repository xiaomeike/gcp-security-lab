#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../scripts/gcp_helpers.sh"

cd "${SCRIPT_DIR}"

echo "[*] Initializing and applying Cloud KMS CMEK lab..."
terraform init -upgrade
terraform apply -auto-approve

echo "[+] Setup complete. Outputs:"
terraform output