#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project)}"
echo "[pre_teardown] Disabling Lab 11 SHA custom module before Terraform destroy (avoids lingering SCC state errors)..."

MODULE_ID="$(gcloud scc manage custom-modules sha list \
  --project="${PROJECT_ID}" \
  --filter="displayName=pcse_lab11_block_public_ip_or_default_sa" \
  --format="value(name.basename())" || true)"

if [[ -n "${MODULE_ID}" ]]; then
  gcloud scc manage custom-modules sha update "${MODULE_ID}" \
    --project="${PROJECT_ID}" \
    --enablement-state=DISABLED \
    --quiet >/dev/null || true
  echo "[pre_teardown] Disabled custom module: ${MODULE_ID}"
fi

echo "[pre_teardown] Complete."
