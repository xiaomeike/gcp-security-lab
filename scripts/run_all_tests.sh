#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
LAB_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Refresh cached GCP metadata & IP once at the start of the suite
if [[ -f "${LAB_ROOT}/config/lab.env" ]]; then
  source "${LAB_ROOT}/config/lab.env" --refresh
fi

# Collect target lab directories (all [0-9][0-9]_* by default, or specific prefixes passed as args)
shopt -s nullglob
TARGET_DIRS=()
if [[ $# -gt 0 ]]; then
  for prefix in "$@"; do
    for d in "${LAB_ROOT}/${prefix}"_*/; do
      TARGET_DIRS+=("${d%/}")
    done
  done
else
  for d in "${LAB_ROOT}"/[0-9][0-9]_*/; do
    TARGET_DIRS+=("${d%/}")
  done
fi

if [[ ${#TARGET_DIRS[@]} -eq 0 ]]; then
  echo "[ERROR] No matching lab directories found." >&2
  exit 1
fi

declare -A RESULTS
PASSED=0
FAILED=0
SKIPPED=0

for lab_dir in "${TARGET_DIRS[@]}"; do
  lab_name="$(basename "${lab_dir}")"
  echo "=================================================================="
  echo "[LAB START] ${lab_name}"
  echo "=================================================================="

  # Find test script (supports 01_test.sh or 01_test_*.sh)
  test_scripts=( "${lab_dir}"/01_test*.sh )
  if [[ ! -x "${lab_dir}/00_setup.sh" ]] || [[ ${#test_scripts[@]} -eq 0 ]]; then
    echo "[SKIP] ${lab_name} (missing executable 00_setup.sh or 01_test*.sh)"
    RESULTS["${lab_name}"]="SKIPPED"
    ((SKIPPED++)) || true
    continue
  fi

  # Guarantee teardown runs for this module even if setup or test fails
  cleanup_module() {
    if [[ -x "${lab_dir}/99_teardown.sh" ]]; then
      echo "[CLEANUP] Tearing down ${lab_name}..."
      "${lab_dir}/99_teardown.sh" || echo "[WARN] Teardown had non-zero exit in ${lab_name}"
    fi
  }

  if (
    set -e
    "${lab_dir}/00_setup.sh"
    for t in "${test_scripts[@]}"; do
      chmod +x "${t}"
      "${t}"
    done
  ); then
    RESULTS["${lab_name}"]="PASS"
    ((PASSED++)) || true
  else
    RESULTS["${lab_name}"]="FAIL"
    ((FAILED++)) || true
  fi

  cleanup_module
done

echo ""
echo "=================================================================="
echo " PCSE LAB SUITE SUMMARY"
echo "=================================================================="
for lab_dir in "${TARGET_DIRS[@]}"; do
  lab_name="$(basename "${lab_dir}")"
  printf "  %-42s : %s\n" "${lab_name}" "${RESULTS[${lab_name}]:-UNKNOWN}"
done
echo "------------------------------------------------------------------"
echo "  PASSED: ${PASSED} | FAILED: ${FAILED} | SKIPPED: ${SKIPPED}"
echo "=================================================================="

[[ ${FAILED} -eq 0 ]]