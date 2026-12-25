#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
[[ -f "${REPO_ROOT}/config/lab.env" ]] && source "${REPO_ROOT}/config/lab.env"

ZONE="${ZONE:-us-central1-a}"
DASHBOARD_NAME="Nginx Stack Monitoring"

echo "==> Deleting custom dashboard(s) named '${DASHBOARD_NAME}'..."
DASHBOARD_IDS=$(gcloud monitoring dashboards list \
  --filter="displayName='${DASHBOARD_NAME}'" \
  --format="value(name)")

for id in ${DASHBOARD_IDS}; do
  gcloud monitoring dashboards delete "${id}" --quiet
done

echo "==> Deleting nginxstack-1, nginxstack-2, and nginxstack-3 in ${ZONE}..."
for i in 1 2 3; do
  if gcloud compute instances describe "nginxstack-${i}" --zone="${ZONE}" &>/dev/null; then
    gcloud compute instances delete "nginxstack-${i}" --zone="${ZONE}" --quiet
  else
    echo "    nginxstack-${i} not found, skipping."
  fi
done

echo "==> Teardown complete."
