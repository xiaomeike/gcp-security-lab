#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project)}"
echo "[post_setup] Verifying Lab 11 SCC custom module simulation readiness..."

echo "[post_setup] Active project-level SHA custom modules:"
gcloud scc manage custom-modules sha list \
  --project="${PROJECT_ID}" \
  --format="table(name.basename(),displayName,enablementState,customConfig.severity)" || true

echo "[post_setup] Triggering ad-hoc VM Manager patch inventory check (non-blocking)..."
gcloud compute os-config patch-deployments list \
  --project="${PROJECT_ID}" \
  --format="table(name.basename(),state,patchConfig.rebootConfig)" || true

echo "[post_setup] Complete."
