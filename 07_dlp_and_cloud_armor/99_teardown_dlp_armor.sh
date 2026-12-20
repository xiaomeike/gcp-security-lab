#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

source "${SCRIPT_DIR}/../config/lab.env"

echo "Destroying Module 07 (Cloud DLP & Cloud Armor) infrastrue..."
terraform -chdir="${SCRIPT_DIR}" destroy -auto-approve -input=false

echo "Module 07 teardown complete."
