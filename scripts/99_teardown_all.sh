#!/usr/bin/env bash
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project)}"
CLUSTER_NAME="${CLUSTER_NAME:-gke-lab-cluster}"
# Leave blank to auto-detect the cluster's zone/region
CLUSTER_LOC="${CLUSTER_LOC:-}"

echo "=== Teardown starting for project: ${PROJECT_ID} ==="

# 1. Delete Kubernetes Service (frontend-external) first so GKE cleans up its Load Balancer
if [[ -z "${CLUSTER_LOC}" ]]; then
  CLUSTER_LOC=$(gcloud container clusters list \
    --project="${PROJECT_ID}" \
    --filter="name=${CLUSTER_NAME}" \
    --format="value(location)" | head -n1 || true)
fi

if [[ -n "${CLUSTER_LOC}" ]]; then
  echo "[1/5] Deleting GKE cluster '${CLUSTER_NAME}' in '${CLUSTER_LOC}' (this also drops the 3 nodes)..."
  gcloud container clusters get-credentials "${CLUSTER_NAME}" \
    --location="${CLUSTER_LOC}" --project="${PROJECT_ID}" --quiet || true
  kubectl delete svc frontend-external --ignore-not-found=true --timeout=60s || true

  gcloud container clusters delete "${CLUSTER_NAME}" \
    --location="${CLUSTER_LOC}" \
    --project="${PROJECT_ID}" \
    --quiet
else
  echo "[1/5] Cluster '${CLUSTER_NAME}' not found — skipping."
fi

# 2. Catch any orphaned forwarding rules (frontend-external LB)
echo "[2/5] Checking for orphaned forwarding rules..."
gcloud compute forwarding-rules list --project="${PROJECT_ID}" \
  --format="value(name,region)" | while read -r NAME REGION; do
    [[ -z "${NAME}" ]] && continue
    echo "  Deleting forwarding rule: ${NAME} (${REGION:-global})"
    if [[ -n "${REGION}" ]]; then
      gcloud compute forwarding-rules delete "${NAME}" --region="${REGION}" --project="${PROJECT_ID}" --quiet || true
    else
      gcloud compute forwarding-rules delete "${NAME}" --global --project="${PROJECT_ID}" --quiet || true
    fi
done

# 3. Clean up Log Sink + Log Bucket + linked BigQuery dataset (tbd-ops-*)
echo "[3/5] Deleting tbd-ops-sink, tbd-ops-log bucket, and tbd_ops_log dataset..."
gcloud logging sinks delete tbd-ops-sink --project="${PROJECT_ID}" --quiet || true
gcloud logging buckets delete tbd-ops-log --location=global --project="${PROJECT_ID}" --quiet || true
bq rm -r -f -d "${PROJECT_ID}:tbd_ops_log" || true

# 4. Run your existing cost guard if present
echo "[4/5] Running cost verification..."
if [[ -x "./98_cost_guard.sh" ]]; then
  ./98_cost_guard.sh
fi

# 5. Final sanity check: zero running VMs, GKE clusters, or forwarding rules
echo "[5/5] Final billable resource check:"
echo "  GKE clusters:"
gcloud container clusters list --project="${PROJECT_ID}" --format="table(name,location,status)" || true
echo "  Compute VMs:"
gcloud compute instances list --project="${PROJECT_ID}" --format="table(name,zone,status)" || true
echo "  Forwarding rules:"
gcloud compute forwarding-rules list --project="${PROJECT_ID}" --format="table(name,region,IPAddress)" || true

echo "=== Teardown complete ==="
