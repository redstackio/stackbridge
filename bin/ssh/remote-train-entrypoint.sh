#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Run StackBridge training on a remote GPU VM.

Usage:
  remote-train-entrypoint.sh --config <training.json> [--export-gguf] [--quant <q4_k_m[,f16,...]>]

Options:
  --config <path>       Training config JSON
  --root-dir <path>     Repo root on the remote machine
  --python <path>       Python interpreter. Default: .venv/bin/python
  --export-gguf         Export GGUF after successful training
  --quant <names>       Comma-separated GGUF quants. Default: q4_k_m
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONFIG=""
PYTHON_BIN="$ROOT_DIR/.venv/bin/python"
PYTHON_BIN_EXPLICIT=0
EXPORT_GGUF=0
EXPORT_QUANT="q4_k_m"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --config)
      CONFIG="$2"
      shift 2
      ;;
    --root-dir)
      ROOT_DIR="$2"
      shift 2
      ;;
    --python)
      PYTHON_BIN="$2"
      PYTHON_BIN_EXPLICIT=1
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

if [[ -z "$CONFIG" ]]; then
  usage >&2
  exit 1
fi

if [[ "$PYTHON_BIN_EXPLICIT" != "1" ]]; then
  PYTHON_BIN="$ROOT_DIR/.venv/bin/python"
fi

if [[ ! -x "$PYTHON_BIN" ]]; then
  echo "Python interpreter not found: $PYTHON_BIN" >&2
  exit 1
fi

CONFIG="$("$PYTHON_BIN" - "$CONFIG" <<'PY'
from pathlib import Path
import sys
print(Path(sys.argv[1]).resolve())
PY
)"

if [[ ! -f "$CONFIG" ]]; then
  echo "Training config not found: $CONFIG" >&2
  exit 1
fi

OUTPUT_DIR="$("$PYTHON_BIN" - "$CONFIG" <<'PY'
from pathlib import Path
import json
import sys

config_path = Path(sys.argv[1]).resolve()
config = json.loads(config_path.read_text(encoding="utf-8"))
output_dir = Path(config["output_dir"])
if not output_dir.is_absolute():
    output_dir = (config_path.parent / output_dir).resolve()
print(output_dir)
PY
)"

RUN_NAME="$(basename "$OUTPUT_DIR")"
LOG_DIR="$ROOT_DIR/artifacts/logs/$RUN_NAME"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/train.log"

echo "Training config : $CONFIG" | tee -a "$LOG_FILE"
echo "Output dir      : $OUTPUT_DIR" | tee -a "$LOG_FILE"
echo "Python          : $PYTHON_BIN" | tee -a "$LOG_FILE"
echo | tee -a "$LOG_FILE"

set +e
"$PYTHON_BIN" "$ROOT_DIR/bin/stackbridge-train-lora" --config "$CONFIG" \
  > >(tee -a "$LOG_FILE") 2>&1
TRAIN_STATUS=$?
set -e

if [[ "$TRAIN_STATUS" -eq 0 && "$EXPORT_GGUF" -eq 1 ]]; then
  IFS=',' read -r -a EXPORT_QUANTS <<< "$EXPORT_QUANT"
  for quant in "${EXPORT_QUANTS[@]}"; do
    quant="${quant//[[:space:]]/}"
    [[ -z "$quant" ]] && continue
    echo | tee -a "$LOG_FILE"
    echo "Exporting GGUF quant: $quant" | tee -a "$LOG_FILE"
    set +e
    "$PYTHON_BIN" "$ROOT_DIR/bin/stackbridge-export-gguf" \
      "$OUTPUT_DIR" \
      --quant "$quant" \
      --no-ollama \
      --system-prompt-file "$ROOT_DIR/prompts/system-prompt.example.txt" \
      >>"$LOG_FILE" 2>&1
    EXPORT_STATUS=$?
    set -e
    if [[ "$EXPORT_STATUS" -ne 0 ]]; then
      TRAIN_STATUS="$EXPORT_STATUS"
      break
    fi
  done
fi

exit "$TRAIN_STATUS"
