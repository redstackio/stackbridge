#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Export one or more GGUF quantizations from an already-trained remote adapter.

Usage:
  export_remote_ggufs.sh --config <training.json> [options]

Options:
  --env-file <path>     Source a shell env file before parsing defaults
  --host <host>         Remote host or public IP
  --ssh-user <user>     Default: ubuntu
  --ssh-key-path <key>  SSH private key path
  --remote-root <path>  Default: /home/<ssh-user>/stackbridge
  --config <path>       Training config whose output_dir is the adapter dir
  --quant <names>       Comma-separated quants. Default: f16,q8_0,q5_k_m,q4_k_m
  --max-seq-length <n>  Export max sequence length. Default: 1024
  --session <name>      tmux session name. Default: remote-gguf-export
  --foreground          Run directly over SSH instead of tmux
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ENV_FILE=""
HOST=""
SSH_USER=""
SSH_KEY_PATH=""
REMOTE_ROOT=""
CONFIG=""
EXPORT_QUANTS="f16,q8_0,q5_k_m,q4_k_m"
MAX_SEQ_LENGTH="1024"
SESSION_NAME="remote-gguf-export"
FOREGROUND=0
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
      EXPORT_QUANTS="$2"
      shift 2
      ;;
    --max-seq-length)
      MAX_SEQ_LENGTH="$2"
      shift 2
      ;;
    --session)
      SESSION_NAME="$2"
      shift 2
      ;;
    --foreground)
      FOREGROUND=1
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

REMOTE_CONFIG="${REMOTE_ROOT}/${CONFIG_ABS#$ROOT_DIR/}"
REMOTE_OUTPUT_DIR="$(python3 - "$CONFIG_ABS" "$ROOT_DIR" "$REMOTE_ROOT" <<'PY'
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
print(remote_root / output_dir.relative_to(local_root))
PY
)"

ssh_opts=(
  -o StrictHostKeyChecking=accept-new
  -o ConnectTimeout=10
  -i "$SSH_KEY_PATH"
)

remote_cmd=$(
  cat <<EOF
set -euo pipefail
cd '$REMOTE_ROOT'
if [[ ! -d '$REMOTE_OUTPUT_DIR' ]]; then
  echo 'Adapter directory not found: $REMOTE_OUTPUT_DIR' >&2
  exit 1
fi
IFS=',' read -r -a quants <<< '$EXPORT_QUANTS'
for quant in "\${quants[@]}"; do
  quant="\${quant//[[:space:]]/}"
  [[ -z "\$quant" ]] && continue
  echo
  echo "Exporting GGUF quant: \$quant"
  ./.venv/bin/python bin/stackbridge-export-gguf \
    '$REMOTE_OUTPUT_DIR' \
    --quant "\$quant" \
    --max-seq-length '$MAX_SEQ_LENGTH' \
    --system-prompt-file prompts/system-prompt.example.txt \
    --no-ollama
done
EOF
)

if [[ "$FOREGROUND" == "1" ]]; then
  ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" "$remote_cmd"
else
  ssh "${ssh_opts[@]}" "${SSH_USER}@${HOST}" \
    "tmux kill-session -t '$SESSION_NAME' 2>/dev/null || true; tmux new-session -d -s '$SESSION_NAME' \"$remote_cmd\""
  echo "Remote GGUF export started."
  echo "Session     : $SESSION_NAME"
  echo "tmux attach : ssh -tt -i $SSH_KEY_PATH $SSH_USER@$HOST 'tmux attach -t $SESSION_NAME'"
fi
