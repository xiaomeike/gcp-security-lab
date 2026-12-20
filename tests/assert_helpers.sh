#!/usr/bin/env bash
set -euo pipefail

assert_cmd_succeeds() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "[PASS] $desc"
  else
    echo "[FAIL] $desc (expected success, got failure)" >&2
    exit 1
  fi
}

assert_cmd_fails() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    echo "[FAIL] $desc (expected DENY/failure, but command succeeded!)" >&2
    exit 1
  else
    echo "[PASS] $desc (correctly blocked)"
  fi
}