#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Pull training artifacts and logs back from a remote GPU VM.

Usage:
  pull_remote_artifacts.sh --config <training.json> [--env-file <path>] [--host <host>] [--ssh-key-path <key>]

Options:
  --env-file <path>     Source a shell env file before parsing defaults
  --host <host>         Remote host or public IP
  --ssh-user <user>     Default: ubuntu
  --ssh-key-path <key>  SSH private key path
  --remote-root <path>  Default: /home/<ssh-user>/stackbridge
  --quant <names>       Pull matching comma-separated GGUF export dirs too. Default: q4_k_m
  --dest-root <path>    Local log pull destination. Default: artifacts/pulls
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE=""
HOST=""
SSH_USER=""
SSH_KEY_PATH=""
REMOTE_ROOT=""
CONFIG=""
EXPORT_QUANT="q4_k_m"
DEST_ROOT="$ROOT_DIR/artifacts/pulls"
HOST_SET=0
SSH_USER_SET=0
SSH_KEY_PATH_SET=0
REMOTE_ROOT_SET=0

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
    --quant)
      EXPORT_QUANT="$2"
      shift 2
      ;;
    --dest-root)
      DEST_ROOT="$2"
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

SSH_USER="${SSH_USER:-ubuntu}"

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

readarray -t resolved_paths < <(python3 - "$CONFIG_ABS" "$ROOT_DIR" "$REMOTE_ROOT" <<'PY'
from pathlib import Path
import json
import sys

config_path = Path(sys.argv[1]).resolve()
local_root = Path(sys.argv[2]).resolve()
remote_root = Path(sys.argv[3]).resolve()
config = json.loads(config_path.read_text(encoding="utf-8"))
output_dir = Path(config["output_dir"])
if not output_dir.is_absolute():
    output_dir = (config_path.parent / output_dir).resolve()
run_name = output_dir.name
remote_output_dir = remote_root / output_dir.relative_to(local_root)
print(output_dir)
print(remote_output_dir)
print(run_name)
PY
)

LOCAL_OUTPUT_DIR="${resolved_paths[0]}"
REMOTE_OUTPUT_DIR="${resolved_paths[1]}"
RUN_NAME="${resolved_paths[2]}"

mkdir -p "$LOCAL_OUTPUT_DIR" "$DEST_ROOT/$RUN_NAME"

ssh_opts=(
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=10
  -i "$SSH_KEY_PATH"
)
printf -v rsync_ssh '%q ' ssh "${ssh_opts[@]}"

rsync -az -e "$rsync_ssh" "${SSH_USER}@${HOST}:$REMOTE_OUTPUT_DIR/" "$LOCAL_OUTPUT_DIR/"

IFS=',' read -r -a EXPORT_QUANTS <<< "$EXPORT_QUANT"
PULLED_GGUF_DIRS=()
for quant in "${EXPORT_QUANTS[@]}"; do
  quant="${quant//[[:space:]]/}"
  [[ -z "$quant" ]] && continue
  LOCAL_GGUF_DIR="${LOCAL_OUTPUT_DIR}_${quant}_gguf"
  REMOTE_GGUF_DIR="${REMOTE_OUTPUT_DIR}_${quant}_gguf"
  if ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "[ -d '$REMOTE_GGUF_DIR' ]"; then
    mkdir -p "$LOCAL_GGUF_DIR"
    rsync -az -e "$rsync_ssh" "${SSH_USER}@${HOST}:$REMOTE_GGUF_DIR/" "$LOCAL_GGUF_DIR/"
    PULLED_GGUF_DIRS+=("$LOCAL_GGUF_DIR")
  fi
done

REMOTE_LOG_DIR="$REMOTE_ROOT/artifacts/logs/$RUN_NAME"
if ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "[ -d '$REMOTE_LOG_DIR' ]"; then
  rsync -az -e "$rsync_ssh" "${SSH_USER}@${HOST}:$REMOTE_LOG_DIR/" "$DEST_ROOT/$RUN_NAME/"
fi

echo "Pulled adapter dir : $LOCAL_OUTPUT_DIR"
echo "Pulled logs        : $DEST_ROOT/$RUN_NAME"
for pulled_dir in "${PULLED_GGUF_DIRS[@]}"; do
  echo "Pulled GGUF dir    : $pulled_dir"
done
