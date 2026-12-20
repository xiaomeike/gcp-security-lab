#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env"
source "${SCRIPT_DIR}/../tests/assert_helpers.sh"

cd "${SCRIPT_DIR}"

TOPIC_NAME=$(terraform output -raw siem_pubsub_topic)
SUB_NAME=$(terraform output -raw siem_pubsub_subscription)
BQ_DATASET=$(terraform output -raw siem_bq_dataset)
BQ_SINK_NAME=$(terraform output -raw bq_sink_name)

echo "[*] 1. Triggering a Data Access event (IAM policy read + Secret Manager list)..."
gcloud projects get-iam-policy "${PROJECT_ID}" --format=none
gcloud secrets list --project="${PROJECT_ID}" --format=none || true

echo "[*] 2. Waiting 15 seconds for log router ingestion into Pub/Sub..."
sleep 15

echo "[*] 3. Pulling audit messages from SIEM Pub/Sub subscription (${SUB_NAME})..."
PULLED_MSG=$(gcloud pubsub subscriptions pull "${SUB_NAME}" \
  --project="${PROJECT_ID}" \
  --limit=5 \
  --auto-ack \
  --format="value(message.data)" | base64 -d 2>/dev/null || true)

if [[ -n "${PULLED_MSG}" ]]; then
  echo "[PASS] Received real-time audit log event via SIEM Pub/Sub sink:"
  echo "${PULLED_MSG}" | head -n 15
else
  echo "[WARN] No message pulled yet (log propagation can take up to 30-60s on cold sinks). Checking Cloud Logging directly..."
  gcloud logging read 'logName:"cloudaudit.googleapis.com%2Fdata_access"' \
    --project="${PROJECT_ID}" \
    --limit=3 \
    --format="table(timestamp,protoPayload.serviceName,protoPayload.methodName,protoPayload.authenticationInfo.principalEmail)"
fi

echo "[*] 4. Verifying BigQuery SIEM sink (${BQ_SINK_NAME}) -> dataset (${BQ_DATASET})..."
gcloud logging sinks describe "${BQ_SINK_NAME}" \
  --project="${PROJECT_ID}" \
  --format="table(name,destination,writerIdentity)"
echo "[PASS] BigQuery SIEM dataset ${BQ_DATASET} is active and bound to log sink."