#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../tests/assert_helpers.sh"

cd "${SCRIPT_DIR}"

# Cluster names (adjust if lab.env uses different variable names)
PROD_CLUSTER="$(terraform output -raw cluster_name)"
DEV_CLUSTER="${PROD_CLUSTER}-dev"
REGION="${REGION}"
PROJECT_ID="${PROJECT_ID}"

DENY_OUT="/tmp/binauthz_deny_$$.out"
DEV_OUT="/tmp/binauthz_dev_allowed_$$.out"

cleanup() {
  rm -f "${DENY_OUT}" "${DEV_OUT}"
  gcloud container clusters get-credentials "${PROD_CLUSTER}" \
    --region "${REGION}" --project "${PROJECT_ID}" >/dev/null 2>&1 || true
  kubectl delete -f manifests/01_pod_blocked.yaml --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete -f manifests/02_pod_breakglass.yaml --ignore-not-found >/dev/null 2>&1 || true

  gcloud container clusters get-credentials "${DEV_CLUSTER}" \
    --region "${REGION}" --project "${PROJECT_ID}" >/dev/null 2>&1 || true
  kubectl delete -f manifests/03_pod_dev_allowed.yaml --ignore-not-found >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "[*] Targeting PROD cluster (${PROD_CLUSTER})..."
gcloud container clusters get-credentials "${PROD_CLUSTER}" \
  --region "${REGION}" --project "${PROJECT_ID}" >/dev/null

echo "[*] 1. Testing unattested pod deployment on PROD (expecting Binary Authorization DENY)..."
if kubectl apply -f manifests/01_pod_blocked.yaml >"${DENY_OUT}" 2>&1; then
  cat "${DENY_OUT}"
  echo "[FAIL] Unattested pod was unexpectedly admitted on PROD!"
  exit 1
fi

cat "${DENY_OUT}"
if grep -qiE "denied by binary authorization|violates_policy" "${DENY_OUT}"; then
  echo "[PASS] Binary Authorization blocked unattested pod on PROD as expected."
else
  echo "[FAIL] Pod creation failed on PROD, but NOT due to Binary Authorization!"
  exit 1
fi

echo "[*] 2. Testing break-glass pod deployment on PROD (annotation: alpha.image-policy.k8s.io/break-glass: 'true')..."
kubectl apply -f manifests/02_pod_breakglass.yaml
echo "[PASS] Break-glass pod admitted on PROD (and logged to Cloud Audit Logs)."

echo "[*] 3. Cleaning up test break-glass pod on PROD..."
kubectl delete -f manifests/02_pod_breakglass.yaml --ignore-not-found

echo "[*] Switching context to DEV cluster (${DEV_CLUSTER})..."
gcloud container clusters get-credentials "${DEV_CLUSTER}" \
  --region "${REGION}" --project "${PROJECT_ID}" >/dev/null

echo "[*] 4. Testing dev-allowed deployment on DEV (cluster_admission_rules: ALWAYS_ALLOW)..."
if kubectl apply -f manifests/03_pod_dev_allowed.yaml >"${DEV_OUT}" 2>&1; then
  cat "${DEV_OUT}"
  echo "[PASS] Unattested pod admitted on DEV via cluster_admission_rules."
else
  cat "${DEV_OUT}"
  echo "[FAIL] Pod deployment failed on DEV (expected ALWAYS_ALLOW)."
  exit 1
fi

echo "[*] 5. Cleaning up test dev-allowed pod on DEV..."
kubectl delete -f manifests/03_pod_dev_allowed.yaml --ignore-not-found

echo "[*] 6. Verifying Cloud Audit Log entries for denial and break-glass override..."

DENY_FILTER='protoPayload.serviceName="k8s.io"
AND protoPayload.methodName="io.k8s.core.v1.pods.create"
AND resource.labels.cluster_name="'"${PROD_CLUSTER}"'"
AND protoPayload.response.message:"Denied by always_deny admission rule"'

BREAKGLASS_FILTER='protoPayload.serviceName="k8s.io"
AND protoPayload.methodName="io.k8s.core.v1.pods.create"
AND resource.labels.cluster_name="'"${PROD_CLUSTER}"'"
AND labels."imagepolicywebhook.image-policy.k8s.io/break-glass"="true"'

FOUND_DENY=""
FOUND_BG=""

# Poll up to 6 times (30s max) to account for Cloud Audit Log ingestion latency
for attempt in {1..6}; do
  if [[ -z "${FOUND_DENY}" ]]; then
    FOUND_DENY=$(gcloud logging read "${DENY_FILTER}" \
      --project="${PROJECT_ID}" \
      --freshness=10m \
      --limit=1 \
      --format="value(timestamp)" 2>/dev/null || true)
  fi

  if [[ -z "${FOUND_BG}" ]]; then
    FOUND_BG=$(gcloud logging read "${BREAKGLASS_FILTER}" \
      --project="${PROJECT_ID}" \
      --freshness=10m \
      --limit=1 \
      --format="value(timestamp)" 2>/dev/null || true)
  fi

  if [[ -n "${FOUND_DENY}" && -n "${FOUND_BG}" ]]; then
    break
  fi
  echo "    Waiting for Cloud Audit Logs to ingest (attempt ${attempt}/6)..."
  sleep 5
done

if [[ -n "${FOUND_DENY}" ]]; then
  echo "[PASS] Found Binary Authorization DENY audit log entry (timestamp: ${FOUND_DENY})."
else
  echo "[FAIL] Binary Authorization DENY audit log entry not found in Cloud Logging."
  exit 1
fi

if [[ -n "${FOUND_BG}" ]]; then
  echo "[PASS] Found Binary Authorization break-glass audit log entry (timestamp: ${FOUND_BG})."
else
  echo "[FAIL] Binary Authorization break-glass audit log entry not found in Cloud Logging."
  exit 1
fi

echo "[DONE] All Binary Authorization lab checks passed."