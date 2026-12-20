#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../tests/assert_helpers.sh

SECRET_ID="$(terraform output -raw secret_id)"
APP_SA="$(terraform output -raw app_sa_email)"
PROJECT="$(gcloud config get-value project)"

assert_cmd_succeeds "Secret Manager version 1 is accessible" \
  bash -c "test -n \"$(gcloud secrets versions access latest --secret=${SECRET_ID})\""

assert_cmd_fails "Org Policy blocks creating JSON keys for Service Account" \
  gcloud iam service-accounts keys create /tmp/leaked-key.json --iam-account="$APP_SA"

assert_cmd_fails "Org Policy blocks creating GCS bucket with legacy fine-grained ACLs" \
  gcloud storage buckets create "gs://${PROJECT}-acl-violation" --location=australia-southeast1 --no-uniform-bucket-level-access