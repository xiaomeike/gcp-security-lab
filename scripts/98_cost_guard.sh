#!/usr/bin/env bash
set -uo pipefail

PROJECT_ID="$(gcloud config get-value project 2>/dev/null)"

echo "=================================================="
echo "💰 GCP COST GUARD - BILLABLE RESOURCE AUDIT"
echo "=================================================="
echo "Project: ${PROJECT_ID:-<none>}"
echo
echo "⚠️  WARNING: These resources may incur charges!"
echo "⚠️  Run this audit AFTER lab teardown."
echo

echo "🔴 [HIGH COST] Compute Engine VM instances"
gcloud compute instances list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🟠 [COST RISK] Persistent disks (even when VM is stopped)"
gcloud compute disks list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🟠 [COST RISK] Reserved external IP addresses"
gcloud compute addresses list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🔴 [HIGH COST] Load balancers / forwarding rules"
gcloud compute forwarding-rules list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🟠 [COST RISK] Cloud Routers / Cloud NAT"
gcloud compute routers list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🔴 [HIGH COST] GKE clusters"
gcloud container clusters list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🔴 [HIGH COST] Cloud SQL instances"
gcloud sql instances list --project="$PROJECT_ID" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🟠 [COST RISK] Cloud Logging sinks (watch for custom BigQuery/Storage exports)"
gcloud logging sinks list --project="$PROJECT_ID" \
  --filter="name!=_Default AND name!=_Required" \
  --format="table(name,destination)" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "🟠 [COST RISK] BigQuery datasets"
bq ls --project_id="$PROJECT_ID" 2>/dev/null || echo "  (bq unavailable or no datasets)"
echo

echo "🟡 [LOW/RISK] Cloud Storage buckets"
gcloud storage buckets list --project="$PROJECT_ID" \
  --format="table(name,location,storage_class)" 2>/dev/null || echo "  (API disabled or no access)"
echo

echo "=================================================="
echo "⚠️  AUDIT COMPLETE"
echo "=================================================="
echo "Check any remaining resources before leaving the lab."
echo "NOTE: API enablement alone does not mean billing."
echo "NOTE: Empty lists do not guarantee zero charges."
