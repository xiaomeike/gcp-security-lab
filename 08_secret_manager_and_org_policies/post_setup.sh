#!/usr/bin/env bash
set -euo pipefail

# Populate secret version out-of-band via stdin (never hits Git or tfstate)
SECRET_ID="$(terraform output -raw secret_id)"
openssl rand -base64 24 | gcloud secrets versions add "$SECRET_ID" --data-file=-
echo "[HOOK] Seeded secret version for ${SECRET_ID}"