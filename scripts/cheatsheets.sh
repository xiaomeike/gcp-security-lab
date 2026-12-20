#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./scripts/cheatsheets.sh          # Print full 01-12 PCSE exam cheatsheet
#   ./scripts/cheatsheets.sh 03       # Print cheatsheet for module 03 only
#   ./scripts/cheatsheets.sh 01 08 09 # Print specific modules

BOLD="\033[1m"
CYAN="\033[36m"
YELLOW="\033[33m"
GREEN="\033[32m"
RESET="\033[0m"

header() {
  echo -e "\n${BOLD}${CYAN}================================================================================${RESET}"
  echo -e "${BOLD}${CYAN} $1${RESET}"
  echo -e "${BOLD}${CYAN}================================================================================${RESET}"
}

cmd_hint() {
  echo -e "  ${GREEN}gcloud verify:${RESET} $1"
}

show_01() {
  header "01 | Workload Identity Federation (WIF) [Domain 1: Access]"
  cat <<'EOF'
  DECISION TABLE:
  - GitHub Actions / AWS / Azure workload -> Workload Identity Federation (short-lived STS tokens, NO JSON keys)
  - Human corporate users (Okta/Entra ID)   -> Workforce Identity Federation (no Google Workspace account needed)
  - Attribute Condition (CEL)             -> REQUIRED to prevent "confused deputy" (e.g., assertion.repository_owner=='org')
  - Service Account Key Creation          -> Block org-wide via constraints/iam.disableServiceAccountKeyCreation
EOF
  cmd_hint "gcloud iam workload-identity-pools list --location=global"
}

show_02() {
  header "02 | Identity-Aware Proxy (IAP) Zero-Trust VM [Domain 2: Network & Boundary]"
  cat <<'EOF'
  DECISION TABLE:
  - SSH/RDP to VMs with NO public IP      -> IAP TCP Forwarding (allow ingress ONLY from 35.235.240.0/20)
  - Context-aware HTTP(S) app access      -> HTTPS Load Balancer + IAP + Access Context Manager (device/IP/geo)
  - IAP fails with 403/connection error   -> Check 3 things: (1) 35.235.240.0/20 firewall, (2) roles/iap.tunnelResourceAccessor, (3) OS Login / VM IAM
EOF
  cmd_hint "gcloud compute start-iap-tunnel <VM> 22 --local-host-port=localhost:2222 --zone=\$ZONE"
}

show_03() {
  header "03 | VPC Service Controls (VPC-SC) [Domain 2: Network & Boundary]"
  cat <<'EOF'
  DECISION TABLE:
  - Prevent data exfiltration via stolen creds -> VPC-SC Perimeter (protects GCP APIs, NOT firewall L3/L4)
  - Roll out without breaking prod traffic     -> Dry-Run Mode (logs violations without blocking)
  - Allow external CI/CD or corporate IP in    -> Access Level (IP subnetwork / device policy / principal)
  - Cross-perimeter BigQuery/GCS data share    -> Ingress / Egress Rules (better than Perimeter Bridge for granular APIs)
  - On-prem access to restricted APIs          -> VPN/Interconnect + restricted.googleapis.com (199.36.153.4/30)
EOF
  cmd_hint "gcloud access-context-manager perimeters describe <PERIMETER> --policy=<POLICY_ID>"
}

show_04() {
  header "04 | Cloud KMS & CMEK [Domain 3: Data Protection]"
  cat <<'EOF'
  DECISION TABLE:
  - Default encryption, zero key mgmt          -> Google-managed keys (GMEK)
  - Customer controls key rotation/revocation  -> CMEK (Cloud KMS; disable key version = instant data lockout)
  - Keys never leave customer-owned HSM/infra  -> Cloud EKM (External Key Manager) or Cloud HSM (FIPS 140-3 L3)
  - Key deletion trap (EXAM CLASSIC)           -> Keys CANNOT be immediately deleted; minimum 24h (default 30d) DESTROY_SCHEDULED
  - Encrypt large files (>64 KiB) locally      -> Envelope Encryption (generate local DEK, wrap DEK with KMS KEK)
EOF
  cmd_hint "gcloud kms keys versions list --key=<KEY> --keyring=<RING> --location=\$REGION"
}

show_05() {
  header "05 | Cloud Audit Logs & SIEM [Domain 4: Operations]"
  cat <<'EOF'
  DECISION TABLE:
  - Who changed IAM/VM/KMS config?             -> Admin Activity Logs (ALWAYS ON, cannot disable, 400-day retention, FREE)
  - Who read/wrote GCS objects or BQ rows?     -> Data Access Logs (OFF by default except BigQuery; high volume/cost)
  - Automated GCP actions (instance repair)    -> System Event Logs (ALWAYS ON, FREE)
  - Immutable compliance / WORM storage        -> Log Router Sink -> GCS Bucket with Locked Retention Policy (Bucket Lock)
  - Multi-project/org-wide SIEM export         -> Aggregated Org/Folder Sink (--include-children) -> Pub/Sub -> Splunk/Chronicle
EOF
  cmd_hint "gcloud logging sinks describe \$SINK_NAME"
}

show_06() {
  header "06 | GKE Binary Authorization [Domain 4: Operations]"
  cat <<'EOF'
  DECISION TABLE:
  - Block unsigned/unverified container images -> Binary Authorization Admission Controller (enforces at Pod creation)
  - Cryptographic proof image passed CI/Vuln   -> Attestor (KMS asymmetric signing key creates Attestation note in Artifact Analysis)
  - Emergency hotfix bypass                    -> Breakglass annotation (alpha.image-policy.k8s.io/break-glass="true") -> triggers Audit Log alert!
  - Existing running pods when policy changes  -> NOT killed automatically; enforced only on new deployments/restarts
EOF
  cmd_hint "gcloud container binauthz policy export"
}

show_07() {
  header "07 | Sensitive Data Protection (DLP) & Cloud Armor [Domain 2 & 3]"
  cat <<'EOF'
  DECISION TABLE:
  - Discover/classify PII in GCS/BQ            -> Cloud DLP Inspection Job (InfoTypes + likelihood threshold)
  - Preserve referential integrity in analytics -> Crypto-Deterministic / FPE (Format-Preserving Encryption) tokenization
  - Irreversible anonymization                 -> Redaction / Masking / Bucketing / K-Anonymity
  - Block OWASP Top 10 (SQLi/XSS) & L7 DDoS    -> Cloud Armor Security Policy attached to Global HTTPS Load Balancer backend
  - Test new WAF rules safely                  -> Preview Mode (logs rule match without blocking traffic)
EOF
  cmd_hint "gcloud compute security-policies describe \$ARMOR_POLICY"
}

show_08() {
  header "08 | Secret Manager & Organization Policies [Domain 1 & 3]"
  cat <<'EOF'
  DECISION TABLE:
  - Store API keys, DB passwords, TLS certs    -> Secret Manager (versioned, IAM per-secret, audit logged)
  - Least-privilege app runtime role           -> roles/secretmanager.secretAccessor (NEVER secretmanager.admin)
  - Prevent secrets in .tf or tfstate          -> Terraform creates secret container + IAM; CI/script injects payload via stdin
  - Enforce guardrails across org/folder       -> Organization Policies (Boolean: disableServiceAccountKeyCreation; List: resourceLocations)
EOF
  cmd_hint "gcloud resource-manager org-policies describe constraints/iam.disableServiceAccountKeyCreation --project=\$PROJECT_ID"
}

show_09() {
  header "09 | Private Service Connect (PSC) & Cloud NGFW [Domain 2: Network]"
  cat <<'EOF'
  DECISION TABLE:
  - Private Google APIs using custom internal IP -> Private Service Connect (PSC) endpoint (all-apis / vpc-sc) + Private DNS (*.googleapis.com)
  - Private Google APIs using fixed Google IPs   -> Private Google Access (199.36.153.8/30 private or 199.36.153.4/30 restricted)
  - Consume SaaS/partner service across VPCs     -> PSC Published Service (Producer Service Attachment -> Consumer PSC Endpoint; avoids VPC peering IP overlap)
  - Block Tor/malicious IPs or filter by FQDN    -> Cloud NGFW Network Firewall Policy (Threat Intelligence lists + L7 FQDN egress rules)
EOF
  cmd_hint "gcloud compute forwarding-rules describe pcsepscendpoint --global"
}

show_10() {
  header "10 | IAM Impersonation, Conditions & Custom Roles [Domain 1: Access]"
  cat <<'EOF'
  DECISION TABLE:
  - Developer/CI needs temporary SA privileges   -> Service Account Impersonation (roles/iam.serviceAccountTokenCreator + --impersonate-service-account)
  - Just-in-time elevated prod access            -> Privileged Access Manager (PAM) with approval workflow + time-bound grant
  - Restrict access by time, IP, or resource path -> IAM Conditions (CEL: request.time, resource.name.startsWith(...))
  - Fine-grained custom permissions              -> Custom Role (avoid basic roles Owner/Editor/Viewer; note permissions in 'TESTING' vs 'SUPPORTED')
EOF
  cmd_hint "gcloud iam roles describe pcseLabScopedStorageReader --project=\$PROJECT_ID"
}

show_11() {
  header "11 | SCC Posture, VPC Flow Logs & VM Hardening [Domain 4: Operations]"
  cat <<'EOF'
  DECISION TABLE:
  - Detect rootkit/boot-level tampering          -> Shielded VM (Secure Boot + vTPM + Integrity Monitoring)
  - Hardware-encrypted memory in-use             -> Confidential VM (AMD SEV / Intel TDX)
  - Centralized vulnerability & threat detection -> Security Command Center (SCC) Premium (Event Threat Detection, Container Threat Detection, SHA)
  - Network forensics / east-west traffic logs   -> VPC Flow Logs (subnet-level; tune sampling/interval for cost vs fidelity)
  - Full payload deep packet inspection (IDS)    -> Packet Mirroring (clones packets to collector ILB) or Cloud IDS
EOF
  cmd_hint "gcloud compute instances describe <VM> --zone=\$ZONE --format='yaml(shieldedInstanceConfig)'"
}

show_12() {
  header "12 | Assured Workloads, Access Transparency & Approval [Domain 5: Compliance]"
  cat <<'EOF'
  DECISION TABLE:
  - Sovereign compliance (IRAP, FedRAMP, EU)     -> Assured Workloads (enforces data residency, KMS, personnel access controls automatically)
  - Audit log of Google support accessing data   -> Access Transparency (near real-time logs with justification/ticket ID)
  - Require customer sign-off before Google access -> Access Approval (cryptographically signed approval before support engineer touches data)
  - Restrict resource deployment to Australia     -> Org Policy: constraints/gcp.resourceLocations -> in:australia-locations
EOF
  cmd_hint "gcloud access-approval settings get"
}

ALL_MODULES=(01 02 03 04 05 06 07 08 09 10 11 12)
TARGETS=("$@")
if [[ ${#TARGETS[@]} -eq 0 ]] || [[ "${TARGETS[0]}" == "all" ]]; then
  TARGETS=("${ALL_MODULES[@]}")
fi

for mod in "${TARGETS[@]}"; do
  case "${mod}" in
    01|1) show_01 ;;
    02|2) show_02 ;;
    03|3) show_03 ;;
    04|4) show_04 ;;
    05|5) show_05 ;;
    06|6) show_06 ;;
    07|7) show_07 ;;
    08|8) show_08 ;;
    09|9) show_09 ;;
    10)   show_10 ;;
    11)   show_11 ;;
    12)   show_12 ;;
    *)
      echo -e "${YELLOW}[WARN] Unknown module '${mod}'. Valid options: 01..12 or 'all'${RESET}" >&2
      ;;
  esac
done
echo ""