#!/usr/bin/env bash
set -euo pipefail

# Resolve repo root regardless of where this script is called from
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
LAB_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Verify canonical targets exist before linking
for target in "config/common.tf" "scripts/00_setup.sh" "scripts/99_teardown.sh"; do
  if [[ ! -f "${LAB_ROOT}/${target}" ]]; then
    echo "[ERROR] Missing canonical target: ${LAB_ROOT}/${target}" >&2
    exit 1
  fi
done

chmod +x "${LAB_ROOT}/scripts/00_setup.sh" "${LAB_ROOT}/scripts/99_teardown.sh"

# Helper: safely replace regular files with a .bak, then ln -sfn
safe_link() {
  local target="$1"
  local link_path="$2"

  if [[ -f "${link_path}" && ! -L "${link_path}" ]]; then
    echo "  [BACKUP] Regular file found -> ${link_path}.bak"
    mv "${link_path}" "${link_path}.bak"
  fi

  ln -sfn "${target}" "${link_path}"
}

shopt -s nullglob
for dir in "${LAB_ROOT}"/[0-9][0-9]_*/; do
  dir_name="$(basename "${dir}")"

  # Skip non-Terraform lab directories (e.g., pure gcloud/bash labs)
  if [[ ! -f "${dir}/main.tf" ]]; then
    echo "[SKIP] ${dir_name} (no main.tf)"
    continue
  fi
  
  echo "[SYNC] ${dir_name}"

  safe_link "../config/common.tf"       "${dir}/common.tf"
  safe_link "../scripts/00_setup.sh"    "${dir}/00_setup.sh"
  safe_link "../scripts/99_teardown.sh" "${dir}/99_teardown.sh"
done

echo "[DONE] All numbered lab directories synced."