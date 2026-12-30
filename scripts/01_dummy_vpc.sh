#!/usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------------
# scripts/01_dummy_vpc.sh
# Creates a minimal, least-privilege custom-mode VPC for monitoring/lab VMs
# (no default VPC, Private Google Access enabled, IAP-only SSH, tagged HTTP).
#
# Usage:
#   ./scripts/01_dummy_vpc.sh --project worker-1 --cidr 10.10.1.0/24
#   ./scripts/01_dummy_vpc.sh --project worker-2 --cidr 10.10.2.0/24 --region us-central1
# ---------------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${REPO_ROOT}/config/lab.env"

# Load defaults from config/lab.env if present
if [[ -f "${ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
fi

# Fallback to active gcloud project directly from local config (no startup overhead)
_read_active_project() {
  local active_cfg cfg_file
  active_cfg="$(cat "${HOME}/.config/gcloud/active_config" 2>/dev/null || echo "default")"
  cfg_file="${HOME}/.config/gcloud/configurations/config_${active_cfg}"
  if [[ -f "${cfg_file}" ]]; then
    awk -F' = ' '/^project = /{print $2; exit}' "${cfg_file}"
  fi
}

# Defaults (override via config/lab.env or CLI flags)
PROJECT_ID="${PROJECT_ID:-$(_read_active_project || true)}"
REGION="${REGION:-us-central1}"
VPC_NAME="${VPC_NAME:-vpc-lab}"
SUBNET_NAME="${SUBNET_NAME:-subnet-lab}"
SUBNET_CIDR="${SUBNET_CIDR:-10.10.1.0/24}"

# Parse CLI flags
while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--project) PROJECT_ID="$2"; shift 2 ;;
    -r|--region)  REGION="$2"; shift 2 ;;
    -n|--vpc)     VPC_NAME="$2"; shift 2 ;;
    -s|--subnet)  SUBNET_NAME="$2"; shift 2 ;;
    -c|--cidr)    SUBNET_CIDR="$2"; shift 2 ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${PROJECT_ID}" ]]; then
  echo "ERROR: PROJECT_ID is required. Set it in config/lab.env or pass --project <ID>." >&2
  exit 1
fi

echo "==> Configuring dummy VPC in project=${PROJECT_ID} region=${REGION} (${VPC_NAME} / ${SUBNET_NAME} ${SUBNET_CIDR})"

# 1. Custom-mode VPC
if gcloud compute networks describe "${VPC_NAME}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] VPC '${VPC_NAME}' already exists."
else
  gcloud compute networks create "${VPC_NAME}" \
    --subnet-mode=custom \
    --project="${PROJECT_ID}"
fi

# 2. Regional subnet with Private Google Access
if gcloud compute networks subnets describe "${SUBNET_NAME}" --region="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] Subnet '${SUBNET_NAME}' already exists in ${REGION}."
else
  gcloud compute networks subnets create "${SUBNET_NAME}" \
    --network="${VPC_NAME}" \
    --region="${REGION}" \
    --range="${SUBNET_CIDR}" \
    --enable-private-ip-google-access \
    --project="${PROJECT_ID}"
fi

# 3. Allow HTTP only to tagged web servers (for external uptime checks)
if gcloud compute firewall-rules describe "allow-http-uptime" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] Firewall rule 'allow-http-uptime' already exists."
else
  gcloud compute firewall-rules create "allow-http-uptime" \
    --network="${VPC_NAME}" \
    --allow=tcp:80 \
    --target-tags=http-server \
    --source-ranges=0.0.0.0/0 \
    --project="${PROJECT_ID}"
fi

# 4. Allow IAP SSH instead of exposing port 22 to the internet
if gcloud compute firewall-rules describe "allow-iap-ssh" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] Firewall rule 'allow-iap-ssh' already exists."
else
  gcloud compute firewall-rules create "allow-iap-ssh" \
    --network="${VPC_NAME}" \
    --allow=tcp:22 \
    --source-ranges=35.235.240.0/20 \
    --project="${PROJECT_ID}"
fi

echo "==> Done: ${VPC_NAME} ready in ${PROJECT_ID}."
