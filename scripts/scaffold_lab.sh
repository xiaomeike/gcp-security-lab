#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
LAB_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

usage() {
  cat <<EOF
Usage: $(basename "$0") <two_digit_num> <snake_case_name> [--with-hooks]

Examples:
  $(basename "$0") 10 iam_impersonation_and_conditions
  $(basename "$0") 11 scc_posture_and_vm_hardening --with-hooks
EOF
  exit 1
}

[[ $# -lt 2 ]] && usage

LAB_NUM="$1"
LAB_SLUG="$2"
WITH_HOOKS="${3:-}"

if [[ ! "${LAB_NUM}" =~ ^[0-9]{2}$ ]]; then
  echo "[ERROR] First argument must be a two-digit number (e.g., 10)." >&2
  exit 1
fi

LAB_DIR="${LAB_ROOT}/${LAB_NUM}_${LAB_SLUG}"
if [[ -e "${LAB_DIR}" ]]; then
  echo "[ERROR] Directory already exists: ${LAB_DIR}" >&2
  exit 1
fi

mkdir -p "${LAB_DIR}"

# 1. Symlink shared engine & provider config
ln -s "../config/common.tf"       "${LAB_DIR}/common.tf"
ln -s "../scripts/00_setup.sh"    "${LAB_DIR}/00_setup.sh"
ln -s "../scripts/99_teardown.sh" "${LAB_DIR}/99_teardown.sh"

# 2. Terraform prototype files
cat > "${LAB_DIR}/variables.tf" <<'EOF'
variable "project_id" { type = string }
variable "region"     { type = string }
variable "zone"       { type = string }
EOF

cat > "${LAB_DIR}/main.tf" <<EOF
# Lab ${LAB_NUM}: ${LAB_SLUG}
# Define GCP security resources and guardrails below.
EOF

cat > "${LAB_DIR}/output.tf" <<'EOF'
# Export resource identifiers needed by 01_test_*.sh or post_setup.sh
EOF

# 3. Verification test suite
TEST_FILE="${LAB_DIR}/01_test_${LAB_SLUG}.sh"
cat > "${TEST_FILE}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../tests/assert_helpers.sh

# Example assertions:
# assert_cmd_succeeds "Authorized action succeeds" gcloud ...
# assert_cmd_fails "Unauthorized action blocked by guardrail" gcloud ...
EOF
chmod +x "${TEST_FILE}"

# 4. Optional Solaris-style lifecycle hooks
if [[ "${WITH_HOOKS}" == "--with-hooks" ]]; then
  for hook in pre_setup.sh post_setup.sh pre_teardown.sh; do
    cat > "${LAB_DIR}/${hook}" <<EOF
#!/usr/bin/env bash
set -euo pipefail

echo "[HOOK:${hook}] Running in \$(basename "\$(pwd)")"
EOF
    chmod +x "${LAB_DIR}/${hook}"
  done
fi

echo "[CREATED] ${LAB_DIR}"
ls -la "${LAB_DIR}"