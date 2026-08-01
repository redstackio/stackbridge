#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
End-to-end SSH workflow for remote GPU training.

This script:
1. waits for SSH
2. syncs this StackBridge checkout to the remote VM
3. bootstraps the VM
4. starts training inside tmux

Required arguments:
  --config <path>       Training config under this repo

Options:
  --env-file <path>     Source a shell env file before parsing defaults
  --host <host>         Remote host or public IP
  --ssh-user <user>     Default: ubuntu
  --ssh-key-path <key>  SSH private key path
  --remote-root <path>  Default: /home/<ssh-user>/stackbridge
  --session <name>      Default: remote-gpu-train
  --wait-attempts <n>   Default: 60
  --wait-seconds <n>    Default: 10
  --skip-sync           Skip rsync before bootstrap
  --skip-bootstrap      Skip bootstrap before train
  --skip-apt            Skip apt package installation during bootstrap
  --refresh-venv        Recreate the remote venv during bootstrap
  --extra-apt-packages <packages>
                       Space-separated apt packages for bootstrap
  --extra-pip-packages <packages>
                       Space-separated pip packages for bootstrap
  --install-flash-attn
                       Install flash-attn during bootstrap
  --flash-attn-package <spec>
                       Pip package spec. Default: flash-attn
  --export-gguf         Export GGUF after successful training
  --quant <names>       Comma-separated GGUF quants. Default: q4_k_m
  --system-site-packages
                       Create venv with --system-site-packages
  --install-guest-agent
                       Install the Lambda guest agent during bootstrap
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE=""
HOST=""
SSH_USER=""
SSH_KEY_PATH=""
REMOTE_ROOT=""
CONFIG=""
SESSION_NAME="remote-gpu-train"
WAIT_ATTEMPTS=60
WAIT_SECONDS=10
SKIP_SYNC=0
SKIP_BOOTSTRAP=0
SKIP_APT=""
REFRESH_VENV=0
EXPORT_GGUF=0
EXPORT_QUANT="q4_k_m"
SYSTEM_SITE_PACKAGES=""
INSTALL_GUEST_AGENT=""
EXTRA_APT_PACKAGES=""
EXTRA_PIP_PACKAGES=""
INSTALL_FLASH_ATTN=""
FLASH_ATTN_PACKAGE=""
SKIP_APT_SET=0
HOST_SET=0
SSH_USER_SET=0
SSH_KEY_PATH_SET=0
REMOTE_ROOT_SET=0
SYSTEM_SITE_PACKAGES_SET=0
INSTALL_GUEST_AGENT_SET=0
EXTRA_APT_PACKAGES_SET=0
EXTRA_PIP_PACKAGES_SET=0
INSTALL_FLASH_ATTN_SET=0
FLASH_ATTN_PACKAGE_SET=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env-file)
      ENV_FILE="$2"
      shift 2
      ;;
    --host)
      HOST="$2"
      HOST_SET=1
      shift 2
      ;;
    --ssh-user)
      SSH_USER="$2"
      SSH_USER_SET=1
      shift 2
      ;;
    --ssh-key-path)
      SSH_KEY_PATH="$2"
      SSH_KEY_PATH_SET=1
      shift 2
      ;;
    --remote-root)
      REMOTE_ROOT="$2"
      REMOTE_ROOT_SET=1
      shift 2
      ;;
    --config)
      CONFIG="$2"
      shift 2
      ;;
    --session)
      SESSION_NAME="$2"
      shift 2
      ;;
    --wait-attempts)
      WAIT_ATTEMPTS="$2"
      shift 2
      ;;
    --wait-seconds)
      WAIT_SECONDS="$2"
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
      SKIP_APT_SET=1
      shift
      ;;
    --refresh-venv)
      REFRESH_VENV=1
      shift
      ;;
    --extra-apt-packages)
      EXTRA_APT_PACKAGES="$2"
      EXTRA_APT_PACKAGES_SET=1
      shift 2
      ;;
    --extra-pip-packages)
      EXTRA_PIP_PACKAGES="$2"
      EXTRA_PIP_PACKAGES_SET=1
      shift 2
      ;;
    --install-flash-attn)
      INSTALL_FLASH_ATTN=1
      INSTALL_FLASH_ATTN_SET=1
      shift
      ;;
    --flash-attn-package)
      FLASH_ATTN_PACKAGE="$2"
      FLASH_ATTN_PACKAGE_SET=1
      shift 2
      ;;
    --export-gguf)
      EXPORT_GGUF=1
      shift
      ;;
    --quant)
      EXPORT_QUANT="$2"
      shift 2
      ;;
    --system-site-packages)
      SYSTEM_SITE_PACKAGES=1
      SYSTEM_SITE_PACKAGES_SET=1
      shift
      ;;
    --install-guest-agent)
      INSTALL_GUEST_AGENT=1
      INSTALL_GUEST_AGENT_SET=1
      shift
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

if [[ -n "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

if [[ "$HOST_SET" != "1" ]]; then
  HOST="${STACKBRIDGE_HOST:-${REMOTE_GPU_HOST:-$HOST}}"
fi
if [[ "$SSH_USER_SET" != "1" ]]; then
  SSH_USER="${STACKBRIDGE_SSH_USER:-${REMOTE_GPU_SSH_USER:-$SSH_USER}}"
fi
if [[ "$SSH_KEY_PATH_SET" != "1" ]]; then
  SSH_KEY_PATH="${STACKBRIDGE_SSH_KEY_PATH:-${REMOTE_GPU_SSH_KEY_PATH:-$SSH_KEY_PATH}}"
fi
if [[ "$REMOTE_ROOT_SET" != "1" ]]; then
  REMOTE_ROOT="${STACKBRIDGE_REMOTE_ROOT:-${REMOTE_GPU_REMOTE_ROOT:-$REMOTE_ROOT}}"
fi
if [[ "$SYSTEM_SITE_PACKAGES_SET" != "1" ]]; then
  SYSTEM_SITE_PACKAGES="${STACKBRIDGE_VENV_SYSTEM_SITE_PACKAGES:-${REMOTE_GPU_VENV_SYSTEM_SITE_PACKAGES:-$SYSTEM_SITE_PACKAGES}}"
fi
if [[ "$INSTALL_GUEST_AGENT_SET" != "1" ]]; then
  INSTALL_GUEST_AGENT="${STACKBRIDGE_INSTALL_GUEST_AGENT:-${REMOTE_GPU_INSTALL_GUEST_AGENT:-$INSTALL_GUEST_AGENT}}"
fi
if [[ "$EXTRA_APT_PACKAGES_SET" != "1" ]]; then
  EXTRA_APT_PACKAGES="${STACKBRIDGE_EXTRA_APT_PACKAGES:-${REMOTE_GPU_EXTRA_APT_PACKAGES:-$EXTRA_APT_PACKAGES}}"
fi
if [[ "$EXTRA_PIP_PACKAGES_SET" != "1" ]]; then
  EXTRA_PIP_PACKAGES="${STACKBRIDGE_EXTRA_PIP_PACKAGES:-${REMOTE_GPU_EXTRA_PIP_PACKAGES:-$EXTRA_PIP_PACKAGES}}"
fi
if [[ "$INSTALL_FLASH_ATTN_SET" != "1" ]]; then
  INSTALL_FLASH_ATTN="${STACKBRIDGE_INSTALL_FLASH_ATTN:-${REMOTE_GPU_INSTALL_FLASH_ATTN:-$INSTALL_FLASH_ATTN}}"
fi
if [[ "$FLASH_ATTN_PACKAGE_SET" != "1" ]]; then
  FLASH_ATTN_PACKAGE="${STACKBRIDGE_FLASH_ATTN_PACKAGE:-${REMOTE_GPU_FLASH_ATTN_PACKAGE:-$FLASH_ATTN_PACKAGE}}"
fi
if [[ "$SKIP_APT_SET" != "1" ]]; then
  SKIP_APT="${STACKBRIDGE_SKIP_APT:-${REMOTE_GPU_SKIP_APT:-$SKIP_APT}}"
fi

SSH_USER="${SSH_USER:-ubuntu}"
SYSTEM_SITE_PACKAGES="${SYSTEM_SITE_PACKAGES:-0}"
INSTALL_GUEST_AGENT="${INSTALL_GUEST_AGENT:-0}"
INSTALL_FLASH_ATTN="${INSTALL_FLASH_ATTN:-0}"
FLASH_ATTN_PACKAGE="${FLASH_ATTN_PACKAGE:-flash-attn}"
SKIP_APT="${SKIP_APT:-0}"

if [[ -z "$HOST" || -z "$SSH_KEY_PATH" || -z "$CONFIG" ]]; then
  usage >&2
  exit 1
fi

if [[ -z "$REMOTE_ROOT" ]]; then
  REMOTE_ROOT="/home/${SSH_USER}/stackbridge"
fi

CONFIG_ABS="$(python3 - "$ROOT_DIR" "$CONFIG" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1]).resolve()
candidate = Path(sys.argv[2])
if not candidate.is_absolute():
    candidate = (root / candidate).resolve()
print(candidate)
PY
)"

if [[ ! -f "$CONFIG_ABS" ]]; then
  echo "Training config not found: $CONFIG_ABS" >&2
  exit 1
fi

case "$CONFIG_ABS" in
  "$ROOT_DIR"/*) ;;
  *)
    echo "--config must point to a file inside this repo." >&2
    exit 1
    ;;
esac

REMOTE_CONFIG="${REMOTE_ROOT}/${CONFIG_ABS#$ROOT_DIR/}"

ssh_opts=(
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=10
  -i "$SSH_KEY_PATH"
)

echo "Waiting for SSH on ${SSH_USER}@${HOST}..."
for _ in $(seq 1 "$WAIT_ATTEMPTS"); do
  if ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "echo ok" >/dev/null 2>&1; then
    break
  fi
  sleep "$WAIT_SECONDS"
done

if ! ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "echo ok" >/dev/null 2>&1; then
  echo "SSH did not become ready on ${HOST}." >&2
  exit 1
fi

if [[ "$SKIP_SYNC" != "1" ]]; then
  bash "$ROOT_DIR/bin/ssh/sync-workspace.sh" \
    --host "$HOST" \
    --ssh-user "$SSH_USER" \
    --ssh-key-path "$SSH_KEY_PATH" \
    --remote-root "$REMOTE_ROOT"
fi

if [[ "$SKIP_BOOTSTRAP" != "1" ]]; then
  ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" \
    "ROOT_DIR='$REMOTE_ROOT' SYSTEM_SITE_PACKAGES='$SYSTEM_SITE_PACKAGES' INSTALL_GUEST_AGENT='$INSTALL_GUEST_AGENT' REFRESH_VENV='$REFRESH_VENV' SKIP_APT='$SKIP_APT' EXTRA_APT_PACKAGES='$EXTRA_APT_PACKAGES' EXTRA_PIP_PACKAGES='$EXTRA_PIP_PACKAGES' INSTALL_FLASH_ATTN='$INSTALL_FLASH_ATTN' FLASH_ATTN_PACKAGE='$FLASH_ATTN_PACKAGE' bash '$REMOTE_ROOT/bin/ssh/bootstrap-ubuntu-gpu.sh'"
fi

remote_cmd="cd '$REMOTE_ROOT' && bash '$REMOTE_ROOT/bin/ssh/remote-train-entrypoint.sh' --config '$REMOTE_CONFIG'"
if [[ "$EXPORT_GGUF" -eq 1 ]]; then
  remote_cmd+=" --export-gguf --quant '$EXPORT_QUANT'"
fi

ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" \
  "tmux kill-session -t '$SESSION_NAME' 2>/dev/null || true; tmux new-session -d -s '$SESSION_NAME' \"$remote_cmd\""

echo
echo "Remote workflow started."
echo "Host        : $HOST"
echo "Remote root : $REMOTE_ROOT"
echo "Session     : $SESSION_NAME"
echo "SSH         : ssh -i $SSH_KEY_PATH $SSH_USER@$HOST"
echo "tmux attach : ssh -tt -i $SSH_KEY_PATH $SSH_USER@$HOST 'tmux attach -t $SESSION_NAME'"
echo
echo "Pull artifacts after training with:"
echo "  bash bin/ssh/pull-artifacts.sh --env-file ${ENV_FILE:-<env-file>} --config ${CONFIG}"
