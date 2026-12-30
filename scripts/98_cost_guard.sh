#!/usr/bin/env bash
set -uo pipefail

PROJECT_ID="${1:-$(gcloud config get-value project 2>/dev/null || true)}"
REGION="${REGION:-us-central1}"
# 1. Check what's actually enabled once (instant)
ENABLED_APIS=$(gcloud services list --enabled --format="value(config.name)")

if [[ -z "${PROJECT_ID}" ]]; then
  echo "❌ Error: No GCP project set. Pass it as an argument or run: gcloud config set project <PROJECT_ID>"
  exit 1
fi

run_check() {
  local label="$1"
  shift
  local api=""

  # Only treat $1 as an API name if it ends with .googleapis.com
  if [[ "$1" == *.googleapis.com ]]; then
    api="$1"
    shift
  fi

  echo
  echo "${label}"

  if [[ -n "${api}" ]] && ! grep -qx "${api}" <<< "${ENABLED_APIS}"; then
    echo "   (skipped — ${api} not enabled)"
    return 0
  fi

  if ! timeout 15s "$@" --project="${PROJECT_ID}" --quiet 2>/dev/null; then
    echo "   (no permission, timed out, or no resources found)"
  fi
}


echo "=================================================="
echo "💰 GCP COST GUARD - BILLABLE RESOURCE AUDIT"
echo "=================================================="
echo "Project: ${PROJECT_ID}"
echo "Default Region: ${REGION}"
echo
echo "⚠️  WARNING: These resources may incur charges!"
echo "⚠️  Run this audit AFTER lab teardown."

# --- HIGH COST ---
run_check "🔴 [HIGH COST] Compute Engine VM instances" \
  gcloud compute instances list

run_check "🔴 [HIGH COST] GKE clusters" \
  gcloud container clusters list

run_check "🔴 [HIGH COST] Cloud IDS endpoints (very high hourly cost!)" \
  gcloud ids endpoints list --location=-

run_check "🔴 [HIGH COST] Cloud SQL instances" \
  gcloud sql instances list

run_check "🔴 [HIGH COST] Load balancers / forwarding rules" \
  gcloud compute forwarding-rules list

# --- APP ENGINE / SERVERLESS / ARTIFACTS ---
run_check "🟠 [COST RISK] Serverless VPC Access connectors (us-central1)" \
  "vpcaccess.googleapis.com" \
  gcloud compute networks vpc-access connectors list --region=us-central1

run_check "🟠 [COST RISK] App Engine services" \
  "appengine.googleapis.com" \
  gcloud app services list

run_check "🟠 [COST RISK] App Engine serving versions" \
  gcloud app versions list --filter="traffic_split>0 OR servingStatus=SERVING"

run_check "🟠 [COST RISK] Cloud Run services" \
  gcloud run services list --platform=managed

run_check "🟠 [COST RISK] Artifact Registry repositories" \
  gcloud artifacts repositories list

# --- NETWORKING & NAT ---
run_check "🟠 [COST RISK] Reserved external IP addresses" \
  gcloud compute addresses list

run_check "🟠 [COST RISK] Cloud Routers" \
  gcloud compute routers list

echo
echo "🟠 [COST RISK] Cloud NAT gateways (per router in ${REGION})"
ROUTERS=$(gcloud compute routers list --project="${PROJECT_ID}" --regions="${REGION}" --format="value(name)" 2>/dev/null || true)
if [[ -n "${ROUTERS}" ]]; then
  for r in ${ROUTERS}; do
    echo "   Router: ${r}"
    gcloud compute routers nats list --project="${PROJECT_ID}" --router="${r}" --region="${REGION}" 2>/dev/null || true
  done
else
  echo "   (no routers found in ${REGION})"
fi

run_check "🟠 [COST RISK] Serverless VPC Access connectors (${REGION})" \
  gcloud compute networks vpc-access connectors list --region="${REGION}"

# --- STORAGE & DATA ---
run_check "🟠 [COST RISK] Persistent disks (even when VM is stopped)" \
  gcloud compute disks list

run_check "🟠 [COST RISK] Compute snapshots & custom images" \
  gcloud compute snapshots list

run_check "🟠 [COST RISK] Custom VM images" \
  gcloud compute images list --no-standard-images

run_check "🟠 [COST RISK] Cloud Logging sinks (watch for custom BigQuery/Storage exports)" \
  gcloud logging sinks list

run_check "🟠 [COST RISK] BigQuery datasets" \
  gcloud beta bigquery datasets list 2>/dev/null || bq ls --project_id="${PROJECT_ID}"

# --- SECURITY / LOW COST ---
run_check "🟡 [LOW/RISK] Cloud KMS keyrings (global)" \
  gcloud kms keyrings list --location=global

run_check "🟡 [LOW/RISK] Secret Manager secrets" \
  gcloud secrets list

run_check "🟡 [LOW/RISK] Cloud Storage buckets" \
  gcloud storage buckets list --format="table(name,location,storageClass)"

echo
echo "=================================================="
echo "⚠️  AUDIT COMPLETE"
echo "=================================================="
echo "Check any remaining resources before leaving the lab."
echo "NOTE: API enablement alone does not mean billing."
echo "NOTE: Empty lists do not guarantee zero charges."
