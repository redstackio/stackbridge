#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ "${STACKBRIDGE_INSTALL_GUEST_AGENT:-${REMOTE_GPU_INSTALL_GUEST_AGENT:-}}" == "" ]]; then
  export STACKBRIDGE_INSTALL_GUEST_AGENT=0
fi
if [[ "${STACKBRIDGE_VENV_SYSTEM_SITE_PACKAGES:-${REMOTE_GPU_VENV_SYSTEM_SITE_PACKAGES:-}}" == "" ]]; then
  export STACKBRIDGE_VENV_SYSTEM_SITE_PACKAGES=0
fi
if [[ "${STACKBRIDGE_SSH_USER:-${REMOTE_GPU_SSH_USER:-}}" == "" ]]; then
  export STACKBRIDGE_SSH_USER=ubuntu
fi

exec bash "$ROOT_DIR/bin/ssh/run-workflow.sh" "$@"
