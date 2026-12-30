#!/usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------------
# scripts/02_dummy_web_vm.sh
# Creates a minimal dummy web server VM for Cloud Monitoring & Logging labs
# (Shielded VM enabled, Ops Agent policy, HTTP server for uptime checks).
#
# Usage:
#   ./scripts/02_dummy_web_vm.sh --project worker-1-519121 --name vm-worker-1-server
#   ./scripts/02_dummy_web_vm.sh --project worker-2-xxxxxx --name vm-worker-2-server --zone us-central1-a
#   ./scripts/02_dummy_web_vm.sh --project worker-1-519121 --name vm-worker-1-server --with-snapshots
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
ZONE="${ZONE:-us-central1-a}"
REGION="${REGION:-${ZONE%-*}}"
VM_NAME="${VM_NAME:-vm-worker-1-server}"
MACHINE_TYPE="${MACHINE_TYPE:-e2-medium}"
SUBNET_NAME="${SUBNET_NAME:-subnet-lab}"
SERVICE_ACCOUNT="${SERVICE_ACCOUNT:-}"
IMAGE_FAMILY="${IMAGE_FAMILY:-debian-13}"
IMAGE_PROJECT="${IMAGE_PROJECT:-debian-cloud}"
WITH_SNAPSHOTS="false"

# Parse CLI flags
while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--project)        PROJECT_ID="$2"; shift 2 ;;
    -z|--zone)           ZONE="$2"; REGION="${2%-*}"; shift 2 ;;
    -n|--name)           VM_NAME="$2"; shift 2 ;;
    -m|--machine-type)   MACHINE_TYPE="$2"; shift 2 ;;
    -s|--subnet)         SUBNET_NAME="$2"; shift 2 ;;
    --service-account)   SERVICE_ACCOUNT="$2"; shift 2 ;;
    --with-snapshots)    WITH_SNAPSHOTS="true"; shift ;;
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

echo "==> Configuring dummy web VM '${VM_NAME}' in project=${PROJECT_ID} zone=${ZONE} (subnet=${SUBNET_NAME})"

# Build optional service-account flag
SA_ARGS=()
if [[ -n "${SERVICE_ACCOUNT}" ]]; then
  SA_ARGS=(--service-account="${SERVICE_ACCOUNT}")
fi

# 1. Create VM instance (idempotent)
if gcloud compute instances describe "${VM_NAME}" --zone="${ZONE}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] VM '${VM_NAME}' already exists."
else
  gcloud compute instances create "${VM_NAME}" \
    --project="${PROJECT_ID}" \
    --zone="${ZONE}" \
    --machine-type="${MACHINE_TYPE}" \
    --network-interface="network-tier=PREMIUM,stack-type=IPV4_ONLY,subnet=${SUBNET_NAME}" \
    --metadata=enable-osconfig=TRUE,startup-script='#!/usr/bin/env bash
      apt-get update -y && apt-get install -y nginx
      echo "<h1>OK from $(hostname)</h1>" > /var/www/html/index.html
      systemctl enable --now nginx' \
    --maintenance-policy=MIGRATE \
    --provisioning-model=STANDARD \
    "${SA_ARGS[@]}" \
    --scopes="https://www.googleapis.com/auth/devstorage.read_only,https://www.googleapis.com/auth/logging.write,https://www.googleapis.com/auth/monitoring.write,https://www.googleapis.com/auth/service.management.readonly,https://www.googleapis.com/auth/servicecontrol,https://www.googleapis.com/auth/trace.append" \
    --tags=http-server \
    --create-disk="auto-delete=yes,boot=yes,device-name=${VM_NAME},image-family=${IMAGE_FAMILY},image-project=${IMAGE_PROJECT},mode=rw,size=10,type=pd-balanced" \
    --shielded-secure-boot \
    --shielded-vtpm \
    --shielded-integrity-monitoring \
    --labels="goog-ops-agent-policy=v2-template-1-7-0,goog-ec-src=vm_add-gcloud" \
    --reservation-affinity=any
fi

# 1.5. Ensure the VM's service account has least-privilege Ops Agent roles (idempotent)
#    (Especially needed when --service-account is omitted and the default Compute Engine SA has no roles.)
VM_SA="$(gcloud compute instances describe "${VM_NAME}" \
  --zone="${ZONE}" \
  --project="${PROJECT_ID}" \
  --format='value(serviceAccounts[0].email)')"

if [[ -n "${VM_SA}" ]]; then
  echo "    ==> Ensuring Ops Agent IAM roles on ${VM_SA}..."
  for ROLE in "roles/logging.logWriter" "roles/monitoring.metricWriter"; do
    gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
      --member="serviceAccount:${VM_SA}" \
      --role="${ROLE}" \
      --condition=None \
      --quiet >/dev/null
  done
  echo "    [ok] Verified roles/logging.logWriter and roles/monitoring.metricWriter on ${VM_SA}."
else
  echo "    [warn] No service account attached to '${VM_NAME}'; skipping IAM bindings."
fi

# 2. Ops Agent policy (idempotent)
POLICY_NAME="goog-ops-agent-v2-template-1-7-0-${ZONE}"
if gcloud compute instances ops-agents policies describe "${POLICY_NAME}" --zone="${ZONE}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "    [ok] Ops Agent policy '${POLICY_NAME}' already exists."
else
  TMP_CFG="$(mktemp)"
  trap 'rm -f "${TMP_CFG}"' EXIT
  cat > "${TMP_CFG}" <<'EOF'
agentsRule:
  packageState: installed
  version: latest
instanceFilter:
  inclusionLabels:
  - labels:
      goog-ops-agent-policy: v2-template-1-7-0
EOF
  gcloud compute instances ops-agents policies create "${POLICY_NAME}" \
    --project="${PROJECT_ID}" \
    --zone="${ZONE}" \
    --file="${TMP_CFG}"
fi

# 3. Optional daily snapshot schedule
if [[ "${WITH_SNAPSHOTS}" == "true" ]]; then
  SCHED_NAME="default-schedule-1"
  if gcloud compute resource-policies describe "${SCHED_NAME}" --region="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
    echo "    [ok] Snapshot schedule '${SCHED_NAME}' already exists."
  else
    gcloud compute resource-policies create snapshot-schedule "${SCHED_NAME}" \
      --project="${PROJECT_ID}" \
      --region="${REGION}" \
      --max-retention-days=14 \
      --on-source-disk-delete=keep-auto-snapshots \
      --daily-schedule \
      --start-time=02:00
  fi

  gcloud compute disks add-resource-policies "${VM_NAME}" \
    --project="${PROJECT_ID}" \
    --zone="${ZONE}" \
    --resource-policies="projects/${PROJECT_ID}/regions/${REGION}/resourcePolicies/${SCHED_NAME}" \
    || echo "    [ok] Snapshot schedule already attached or skipped."
fi

# Print external IP for easy Uptime Check setup
EXT_IP="$(gcloud compute instances describe "${VM_NAME}" --zone="${ZONE}" --project="${PROJECT_ID}" --format='get(networkInterfaces[0].accessConfigs[0].natIP)')"
echo "==> Done: '${VM_NAME}' ready in ${PROJECT_ID} (External IP: ${EXT_IP})"
