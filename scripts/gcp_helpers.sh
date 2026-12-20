#!/usr/bin/env bash
set -euo pipefail

_HELPERS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${_HELPERS_DIR}/../config/lab.env"

get_pool_state() {
  local pool_id="$1"
  local project_id="$2"
  local output rc

  set +e
  output=$(gcloud iam workload-identity-pools describe "${pool_id}" \
    --location="global" \
    --project="${project_id}" \
    --format="value(state)" 2>&1)
  rc=$?
  set -e

  if [[ ${rc} -eq 0 ]]; then
    echo "${output}"
    return 0
  elif [[ "${output}" == *"NOT_FOUND"* ]]; then
    echo "NOT_FOUND"
    return 0
  else
    echo "FATAL: Failed to describe Workload Identity Pool (${pool_id}): ${output}" >&2
    return "${rc}"
  fi
}