#!/usr/bin/env bash
set -euo pipefail

# Verify active project before building
echo "Active GCP Project: $(gcloud config get-value project)"

# 1. Networks
gcloud compute networks create mynetwork --subnet-mode=auto
gcloud compute networks create managementnet --subnet-mode=custom
gcloud compute networks create privatenet --subnet-mode=custom

# 2. Custom Subnets (non-overlapping, outside 10.128.0.0/9)
gcloud compute networks subnets create managementsubnet-us \
  --network=managementnet \
  --region=us-central1 \
  --range=10.130.0.0/20

gcloud compute networks subnets create privatesubnet-us \
  --network=privatenet \
  --region=us-central1 \
  --range=172.16.0.0/24

# 3. Firewall rules (ICMP, SSH, RDP)
for NET in mynetwork managementnet privatenet; do
  gcloud compute firewall-rules create "${NET}-allow-icmp-ssh-rdp" \
    --network="$NET" \
    --allow=icmp,tcp:22,tcp:3389 \
    --source-ranges=0.0.0.0/0
done

# 4. Minimal Test VMs (e2-micro to keep sandbox costs negligible)
gcloud compute instances create mynet-us-vm \
  --zone=us-central1-a \
  --machine-type=e2-micro \
  --network=mynetwork \
  --subnet=mynetwork

gcloud compute instances create privatenet-us-vm \
  --zone=us-central1-a \
  --machine-type=e2-micro \
  --network=privatenet \
  --subnet=privatesubnet-us

echo "Lab environment ready."