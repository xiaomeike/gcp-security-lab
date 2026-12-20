#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config/lab.env" 2>/dev/null || true

BASE_PREFIX="${LAB_PREFIX:-pcse-lab}"
LAB_NUM="$(basename "${SCRIPT_DIR}")"
LAB_NUM="${LAB_NUM:0:2}"
LAB_PREFIX="${BASE_PREFIX}${LAB_NUM}"
VPC_NAME="${LAB_PREFIX}-vpc"
SUBNET_NAME="${LAB_PREFIX}-subnet"
#PSC_RULE="${LAB_PREFIX}-allapis"
PSC_RULE="pcsepscendpoint"
NGFW_POLICY="${LAB_PREFIX}-ngfw-policy"
DNS_ZONE="${LAB_PREFIX}-googleapis-psc"

echo "=== Lab 09 Verification: PSC & NGFW ==="

echo "[1/4] Checking VPC: ${VPC_NAME}"
gcloud compute networks describe "${VPC_NAME}" --format="value(name,routingConfig.routingMode)"

echo "[2/4] Checking Private Google Access on subnet: ${SUBNET_NAME}"
PGA=$(gcloud compute networks subnets describe "${SUBNET_NAME}" \
  --region="${REGION:-australia-southeast1}" \
  --format="value(privateIpGoogleAccess)")
[[ "${PGA}" == "True" ]] && echo "PASS: privateIpGoogleAccess=True" || { echo "FAIL: privateIpGoogleAccess=${PGA}"; exit 1; }

echo "[3/4] Checking PSC forwarding rule: ${PSC_RULE}"
gcloud compute forwarding-rules describe "${PSC_RULE}" --global \
  --format="table(name,IPAddress,target)"

echo "[4/4] Checking NGFW Policy & rules on VPC: ${VPC_NAME}"
gcloud compute networks get-effective-firewalls "${VPC_NAME}" --format=json \
  | jq -r '.firewallPolicys[] | select(.name == "'"${NGFW_POLICY}"'") | .rules[] | "\(.priority)\t\(.direction)\t\(.action)\tlog=\(.enableLogging)\t\(.description)"' \
  | column -t -s $'\t'

echo "[5/5] Checking Private DNS Zone & *.googleapis.com record: ${DNS_ZONE}"
gcloud dns record-sets list \
  --zone="${DNS_ZONE}" \
  --format="table(name,type,ttl,rrdatas)"

echo "=== All Lab 09 checks passed ==="
