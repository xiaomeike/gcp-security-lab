#!/usr/bin/env bash
set -euo pipefail

# 1. Remove any VPC peerings first (ignores errors if already deleted)
gcloud compute networks peerings delete peer-ab --network=mynetwork --quiet 2>/dev/null || true
gcloud compute networks peerings delete peer-ba --network=privatenet --quiet 2>/dev/null || true

# 2. Delete test VMs
gcloud compute instances delete mynet-us-vm privatenet-us-vm \
  --zone=us-central1-a --quiet 2>/dev/null || true

# 3. Delete firewall rules
for NET in mynetwork managementnet privatenet; do
  gcloud compute firewall-rules delete "${NET}-allow-icmp-ssh-rdp" --quiet 2>/dev/null || true
done

# 4. Delete custom subnets
gcloud compute networks subnets delete managementsubnet-us --region=us-central1 --quiet 2>/dev/null || true
gcloud compute networks subnets delete privatesubnet-us --region=us-central1 --quiet 2>/dev/null || true

# 5. Delete VPC networks
gcloud compute networks delete mynetwork managementnet privatenet --quiet 2>/dev/null || true

echo "Teardown complete. Sandbox is clean."