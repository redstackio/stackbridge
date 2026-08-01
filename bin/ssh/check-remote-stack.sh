#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Sync, bootstrap, and inspect the remote Python/CUDA training stack.

Required arguments:
  --env-file <path>     Source a shell env file before parsing defaults

Options:
  --host <host>         Remote host or public IP
  --ssh-user <user>     Default: ubuntu
  --ssh-key-path <key>  SSH private key path
  --remote-root <path>  Default: /home/<ssh-user>/stackbridge
  --skip-sync           Skip rsync before bootstrap
  --skip-bootstrap      Skip bootstrap before inspection
  --skip-apt            Skip apt package installation during bootstrap
  --refresh-venv        Recreate the remote venv during bootstrap
  --extra-apt-packages <packages>
  --extra-pip-packages <packages>
  --install-flash-attn
  --flash-attn-package <spec>
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE=""
HOST=""
SSH_USER=""
SSH_KEY_PATH=""
REMOTE_ROOT=""
SKIP_SYNC=0
SKIP_BOOTSTRAP=0
SKIP_APT=""
REFRESH_VENV=0
EXTRA_APT_PACKAGES=""
EXTRA_PIP_PACKAGES=""
INSTALL_FLASH_ATTN=""
FLASH_ATTN_PACKAGE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env-file)
      ENV_FILE="$2"
      shift 2
      ;;
    --host)
      HOST="$2"
      shift 2
      ;;
    --ssh-user)
      SSH_USER="$2"
      shift 2
      ;;
    --ssh-key-path)
      SSH_KEY_PATH="$2"
      shift 2
      ;;
    --remote-root)
      REMOTE_ROOT="$2"
      shift 2
      ;;
    --skip-sync)
      SKIP_SYNC=1
      shift
      ;;
    --skip-bootstrap)
      SKIP_BOOTSTRAP=1
      shift
      ;;
    --skip-apt)
      SKIP_APT=1
      shift
      ;;
    --refresh-venv)
      REFRESH_VENV=1
      shift
      ;;
    --extra-apt-packages)
      EXTRA_APT_PACKAGES="$2"
      shift 2
      ;;
    --extra-pip-packages)
      EXTRA_PIP_PACKAGES="$2"
      shift 2
      ;;
    --install-flash-attn)
      INSTALL_FLASH_ATTN=1
      shift
      ;;
    --flash-attn-package)
      FLASH_ATTN_PACKAGE="$2"
      shift 2
      ;;
    --help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "$ENV_FILE" ]]; then
  usage >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a
HOST="${HOST:-${STACKBRIDGE_HOST:-${REMOTE_GPU_HOST:-}}}"
SSH_USER="${SSH_USER:-${STACKBRIDGE_SSH_USER:-${REMOTE_GPU_SSH_USER:-ubuntu}}}"
SSH_KEY_PATH="${SSH_KEY_PATH:-${STACKBRIDGE_SSH_KEY_PATH:-${REMOTE_GPU_SSH_KEY_PATH:-}}}"
REMOTE_ROOT="${REMOTE_ROOT:-${STACKBRIDGE_REMOTE_ROOT:-${REMOTE_GPU_REMOTE_ROOT:-/home/${SSH_USER}/stackbridge}}}"
EXTRA_APT_PACKAGES="${EXTRA_APT_PACKAGES:-${STACKBRIDGE_EXTRA_APT_PACKAGES:-${REMOTE_GPU_EXTRA_APT_PACKAGES:-}}}"
EXTRA_PIP_PACKAGES="${EXTRA_PIP_PACKAGES:-${STACKBRIDGE_EXTRA_PIP_PACKAGES:-${REMOTE_GPU_EXTRA_PIP_PACKAGES:-}}}"
INSTALL_FLASH_ATTN="${INSTALL_FLASH_ATTN:-${STACKBRIDGE_INSTALL_FLASH_ATTN:-${REMOTE_GPU_INSTALL_FLASH_ATTN:-0}}}"
FLASH_ATTN_PACKAGE="${FLASH_ATTN_PACKAGE:-${STACKBRIDGE_FLASH_ATTN_PACKAGE:-${REMOTE_GPU_FLASH_ATTN_PACKAGE:-flash-attn}}}"
SKIP_APT="${SKIP_APT:-${STACKBRIDGE_SKIP_APT:-${REMOTE_GPU_SKIP_APT:-0}}}"

if [[ -z "$HOST" || -z "$SSH_KEY_PATH" ]]; then
  usage >&2
  exit 1
fi

ssh_opts=(
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=10
  -i "$SSH_KEY_PATH"
)

if [[ "$SKIP_SYNC" != "1" ]]; then
  bash "$ROOT_DIR/bin/ssh/sync-workspace.sh" \
    --host "$HOST" \
    --ssh-user "$SSH_USER" \
    --ssh-key-path "$SSH_KEY_PATH" \
    --remote-root "$REMOTE_ROOT"
fi

if [[ "$SKIP_BOOTSTRAP" != "1" ]]; then
  ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" \
    "ROOT_DIR='$REMOTE_ROOT' SYSTEM_SITE_PACKAGES='${STACKBRIDGE_VENV_SYSTEM_SITE_PACKAGES:-${REMOTE_GPU_VENV_SYSTEM_SITE_PACKAGES:-0}}' INSTALL_GUEST_AGENT='${STACKBRIDGE_INSTALL_GUEST_AGENT:-${REMOTE_GPU_INSTALL_GUEST_AGENT:-0}}' REFRESH_VENV='$REFRESH_VENV' SKIP_APT='$SKIP_APT' EXTRA_APT_PACKAGES='$EXTRA_APT_PACKAGES' EXTRA_PIP_PACKAGES='$EXTRA_PIP_PACKAGES' INSTALL_FLASH_ATTN='$INSTALL_FLASH_ATTN' FLASH_ATTN_PACKAGE='$FLASH_ATTN_PACKAGE' bash '$REMOTE_ROOT/bin/ssh/bootstrap-ubuntu-gpu.sh'"
fi

ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" \
  "'$REMOTE_ROOT/.venv/bin/python' '$REMOTE_ROOT/bin/stackbridge-inspect-stack'"
