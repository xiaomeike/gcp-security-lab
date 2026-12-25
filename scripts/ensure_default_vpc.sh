#!/usr/bin/env bash
set -euo pipefail

ensure_rule() {
  local name="$1"
  local rules="$2"
  local source_ranges="$3"
  local priority="65534"

  if ! gcloud compute firewall-rules describe "${name}" &>/dev/null; then
    echo "    [MISSING] Creating firewall rule ${name}..."
    gcloud compute firewall-rules create "${name}" \
      --network=default \
      --direction=INGRESS \
      --action=ALLOW \
      --priority="${priority}" \
      --rules="${rules}" \
      --source-ranges="${source_ranges}"
  else
    # Repair priority, rules, or source ranges if they drifted from OOTB
    local current_priority current_ranges
    current_priority="$(gcloud compute firewall-rules describe "${name}" --format='value(priority)')"
    current_ranges="$(gcloud compute firewall-rules describe "${name}" --format='csv[no-heading](sourceRanges)')"

    if [[ "${current_priority}" != "${priority}" || "${current_ranges}" != "${source_ranges}" ]]; then
      echo "    [DRIFT] Repairing firewall rule ${name} to OOTB defaults..."
      gcloud compute firewall-rules update "${name}" \
        --priority="${priority}" \
        --rules="${rules}" \
        --source-ranges="${source_ranges}"
    else
      echo "    [OK] Firewall rule ${name} matches OOTB."
    fi
  fi
}

echo "[DEFAULT-VPC] Checking default VPC network..."
if ! gcloud compute networks describe default &>/dev/null; then
  echo "    [MISSING] Creating default VPC (auto-mode, regional routing)..."
  gcloud compute networks create default \
    --subnet-mode=auto \
    --bgp-routing-mode=regional
else
  # Repair subnet mode or BGP routing mode if drifted
  SUBNET_MODE="$(gcloud compute networks describe default --format='value(autoCreateSubnetworks)')"
  ROUTING_MODE="$(gcloud compute networks describe default --format='value(routingConfig.routingMode)')"

  if [[ "${SUBNET_MODE}" != "True" ]]; then
    echo "    [DRIFT] Switching default VPC back to auto subnet mode..."
    gcloud compute networks update default --switch-to-custom-subnet-mode=false || \
      echo "    [WARN] Cannot revert a custom-mode VPC to auto-mode in place; recreate it if required."
  fi

  if [[ "${ROUTING_MODE}" != "REGIONAL" ]]; then
    echo "    [DRIFT] Resetting default VPC BGP routing mode to REGIONAL..."
    gcloud compute networks update default --bgp-routing-mode=regional
  else
    echo "    [OK] default VPC matches OOTB (auto-mode, REGIONAL)."
  fi
fi

echo "[DEFAULT-VPC] Checking OOTB firewall rules..."
ensure_rule "default-allow-internal" "tcp:0-65535,udp:0-65535,icmp" "10.128.0.0/9"
ensure_rule "default-allow-ssh"      "tcp:22"                       "0.0.0.0/0"
ensure_rule "default-allow-rdp"      "tcp:3389"                     "0.0.0.0/0"
ensure_rule "default-allow-icmp"     "icmp"                         "0.0.0.0/0"

echo "[DEFAULT-VPC] Verification complete."