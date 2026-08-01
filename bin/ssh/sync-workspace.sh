#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Sync the StackBridge workspace to a remote VM over SSH.

Usage:
  sync-workspace.sh --host <host> --ssh-key-path <key> [--ssh-user ubuntu] [--remote-root /path]
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HOST=""
SSH_USER="${STACKBRIDGE_SSH_USER:-${REMOTE_GPU_SSH_USER:-ubuntu}}"
SSH_KEY_PATH="${STACKBRIDGE_SSH_KEY_PATH:-${REMOTE_GPU_SSH_KEY_PATH:-}}"
REMOTE_ROOT="${STACKBRIDGE_REMOTE_ROOT:-${REMOTE_GPU_REMOTE_ROOT:-/home/${SSH_USER}/stackbridge}}"

while [[ $# -gt 0 ]]; do
  case "$1" in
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

if [[ -z "$HOST" || -z "$SSH_KEY_PATH" ]]; then
  usage >&2
  exit 1
fi

ssh_opts=(
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=10
  -i "$SSH_KEY_PATH"
)

printf -v rsync_ssh '%q ' ssh "${ssh_opts[@]}"
project_exclude_args=(
  --exclude ".git/"
  --exclude ".venv/"
  --exclude "artifacts/"
  --exclude "__pycache__/"
  --exclude ".pytest_cache/"
  --exclude "*.pyc"
  --exclude "*.pyo"
  --exclude "*.swp"
  --exclude "*.local.env"
  --exclude ".env"
  --exclude ".DS_Store"
)

ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "mkdir -p '$REMOTE_ROOT'"

rsync -az --delete -e "$rsync_ssh" "${project_exclude_args[@]}" \
  "$ROOT_DIR/" "${SSH_USER}@${HOST}:$REMOTE_ROOT/"

echo "Workspace synced to ${SSH_USER}@${HOST}:$REMOTE_ROOT"
